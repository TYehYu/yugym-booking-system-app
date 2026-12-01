-- ═══════════════════════════════════════════════════════════════════════════════════════
-- 特休年度結算：單一原子入口 fn_leave_settle（＋受控手動調整 fn_leave_adjust、誤結算更正 fn_leave_correct）、特休排班與結算共用鎖、結算證據保護
-- 狀態：候選（尚未在任何資料庫執行；套用需使用者明確核准，測試庫先行）
-- 設計：docs/handoff/leave-settle-impl/README_交由Codex驗收.md ／ docs/handoff/leave-settle-design/DESIGN_現況版.md
-- 正式庫實況依據：Codex 唯讀 review-evidence/leave-settle-design-20261129（leave_settlements 12 欄、unique(emp_id,year)、FK cascade、
--   ls_admin=is_admin()、employees_update、fn_employees_guard、admin_full_hr 受 hr_settings 開關影響）
-- 本檔不改任何既有資料；只「加」欄位／表／函式／觸發器，並收回 leave_settlements 的直接寫入。
-- ═══════════════════════════════════════════════════════════════════════════════════════
begin;

do $g$
declare r record; v_bad text;
begin
  if to_regclass('public.leave_settlements') is null or to_regclass('public.employees') is null or to_regclass('public.shifts') is null then
    raise exception 'MIGRATION 中止：缺少 leave_settlements／employees／shifts';
  end if;
  -- 同名物件衝突：任何 fn_leave_* 函式、trg_leave_* 觸發器、leave_account_audit 表、本批新增欄位／索引，只要已存在就中止（不覆蓋、不沿用）
  select string_agg(p.oid::regprocedure::text, ', ') into v_bad from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'fn\_leave\_%';
  if v_bad is not null then raise exception 'MIGRATION 中止：已存在同名函式 %（不覆蓋）', v_bad; end if;
  select string_agg(g.tgname || '@' || c.relname, ', ') into v_bad from pg_trigger g join pg_class c on c.oid = g.tgrelid where g.tgname like 'trg\_leave\_%' and not g.tgisinternal;
  if v_bad is not null then raise exception 'MIGRATION 中止：已存在同名觸發器 %（不覆蓋）', v_bad; end if;
  if to_regclass('public.leave_account_audit') is not null or to_regclass('public.leave_settlement_corrections') is not null
     or to_regclass('public.leave_settlements_op_id_key') is not null then
    raise exception 'MIGRATION 中止：已存在 leave_account_audit、leave_settlement_corrections 或 leave_settlements_op_id_key（不覆蓋）';
  end if;
  select string_agg(column_name, ', ') into v_bad from information_schema.columns where table_schema = 'public' and
    ((table_name = 'leave_settlements' and column_name in ('carry_remain','earned_remain','earned_disposition','cashout_hourly','cashout_amount','hourly_source','basis','op_id','actor_id','rule_version','pre_state','post_state'))
     or (table_name = 'employees' and column_name = 'al_account_year'));
  if v_bad is not null then raise exception 'MIGRATION 中止：本批要新增的欄位已存在 %（不沿用）', v_bad; end if;
  -- 結構期望：leave_settlements 正好是正式庫的 12 欄（名稱／型別／NOT NULL）
  select string_agg(x, ',' order by x) into v_bad from (
    select column_name || ':' || data_type || ':' || is_nullable as x from information_schema.columns where table_schema = 'public' and table_name = 'leave_settlements') q;
  if v_bad is distinct from 'carry_hours:numeric:NO,carryover_hours:numeric:NO,cashout_hours:numeric:NO,created_at:timestamp with time zone:NO,earned_hours:numeric:NO,emp_id:text:NO,id:text:NO,note:text:YES,operator:text:YES,settled_date:date:NO,used_hours:numeric:NO,year:integer:NO' then
    raise exception 'MIGRATION 中止：leave_settlements 欄位與預期的正式結構不同：%', v_bad;
  end if;
  for r in select * from (values ('al_carry_hours','numeric','NO'),('al_earned_hours','numeric','NO'),('al_settled_year','integer','YES'),('hire_date','date','YES'),('resign_date','date','YES')) v(c,t,n) loop
    if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'employees' and column_name = r.c and data_type = r.t and is_nullable = r.n) then
      raise exception 'MIGRATION 中止：employees.% 的型別／NOT NULL 與預期不同', r.c;
    end if;
  end loop;
  for r in select * from (values ('id','text'),('emp_id','text'),('date','date'),('leave_type','text'),('leave_hours','numeric')) v(c,t) loop
    if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'shifts' and column_name = r.c and data_type = r.t) then
      raise exception 'MIGRATION 中止：shifts.% 的型別與預期不同', r.c;
    end if;
  end loop;
  if not exists (select 1 from pg_constraint where conname = 'leave_settlements_emp_id_year_key' and contype = 'u')
     or not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'leave_settlements' and policyname = 'ls_admin')
     or to_regprocedure('public.is_admin()') is null or to_regprocedure('public.current_employee_id()') is null
     or to_regprocedure('public.fn_employees_guard()') is null
     or not exists (select 1 from pg_trigger g where g.tgname = 'trg_employees_guard' and g.tgrelid = 'public.employees'::regclass and g.tgenabled = 'O') then
    raise exception 'MIGRATION 中止：unique(emp_id,year)／ls_admin 政策／is_admin／current_employee_id／fn_employees_guard 與預期不同（沿用既有守衛的前提不成立）';
  end if;
end $g$;

-- ── 1. 欄位語意對照（正式 leave_settlements 原本只有 12 欄；前端舊寫入的欄位多數不存在）──────────────
-- 既有欄位的語意（本批固定如下；不得混用）：
--   carry_hours     ＝ 結算當下「去年結轉」總額（al_carry_hours，尚未扣用）
--   earned_hours    ＝ 結算當下「有效本年新增」（離職年度已按在職比例折算）
--   used_hours      ＝ 該年度排班「特休」已用時數合計
--   cashout_hours   ＝ 折薪時數（去年結轉剩餘＋〔選折薪時〕本年新增剩餘）
--   carryover_hours ＝ 結轉到明年的時數（＝舊前端的 carry_forward_hours）
--   settled_date    ＝ 結算當日（台北日期）
--   operator        ＝ 操作者姓名快照；actor_id（新）＝操作者員工 id
--   note            ＝ 不使用（保留 null）
-- 新增欄位（皆可為 null；舊資料不回填；與上列不等義者另立，不硬當同義）：
alter table public.leave_settlements
  add column carry_remain numeric,            -- 去年結轉「剩餘」（折薪歸零）；≠ carry_hours（總額）
  add column earned_remain numeric,           -- 本年新增剩餘
  add column earned_disposition text,         -- carry | cash | none_needed
  add column cashout_hourly numeric,          -- 折薪估算時薪（前端輸入，非薪資單）
  add column cashout_amount numeric,          -- 折薪估算金額＝round(去年結轉剩餘×時薪)＋round(〔折薪時〕新增剩餘×時薪)，兩段各自四捨五入再相加
  add column hourly_source text,
  add column basis jsonb,                     -- 完整計算依據（後端重算值）
  add column op_id text,
  add column actor_id text,
  add column rule_version text,
  add column pre_state jsonb,                 -- 員工 al_* 結算前
  add column post_state jsonb;                -- 員工 al_* 結算後
create unique index leave_settlements_op_id_key on public.leave_settlements(op_id) where op_id is not null;

-- 帳戶所屬年度（明確初始化，不由可變的到職日推定）：
--   現有帳戶（本 migration 當下已存在的員工）一律＝2026（業主定案；不改任何特休時數）；之後新增的員工為 null＝尚未初始化，
--   結算與調整一律拒絕，直到管理員在「特休調整」明確選定年度（併入既有受控流程 fn_leave_adjust，不是另一套結算）。
alter table public.employees add column al_account_year integer;
alter table public.employees add constraint employees_al_account_year_chk check (al_account_year is null or al_account_year >= 2026);
update public.employees set al_account_year = 2026 where al_account_year is null;

-- ── 2. 不可變稽核表（結算與手動調整每一次）──────────────────────────────────────────────
create table public.leave_account_audit (
  id         text primary key,
  op_id      text not null unique,
  kind       text not null check (kind in ('settle','adjust','correct')),
  emp_id     text not null,              -- 刻意不加 FK：員工資料變動不能影響證據
  year       integer,
  params     jsonb not null,             -- 穩定參數（冪等／衝突判斷）
  result     jsonb not null,             -- 首次結果（重放原樣回傳，不會被改寫）
  before     jsonb,
  after      jsonb,
  actor_id   text not null,
  actor_name text,
  created_at timestamptz not null default now()
);
alter table public.leave_account_audit enable row level security;
revoke all on public.leave_account_audit from public, anon, authenticated, service_role;
-- 證據表：只給 select（不依一般新表模板給四個權限——寫入只有 SECURITY DEFINER 函式；update／delete／truncate 另有觸發器擋）
grant select on public.leave_account_audit to authenticated;
grant select on public.leave_account_audit to service_role;
create policy leave_audit_select on public.leave_account_audit for select to authenticated using ((select is_admin()));

-- ── 3. 證據保護：leave_settlements 與稽核表不可修改、不可刪除、不可 TRUNCATE（含員工刪除的 FK 連動）────────
create or replace function public.fn_leave_evidence_guard() returns trigger
language plpgsql set search_path to 'public','pg_temp' as $function$
begin
  raise exception 'LEAVE.EVIDENCE_PROTECTED: 特休結算證據（%）不可修改、刪除或清空；員工刪除若牽動結算紀錄也會被擋。更正請走受控處理方案', TG_TABLE_NAME;
end $function$;
revoke all on function public.fn_leave_evidence_guard() from public, anon, authenticated, service_role;
create trigger trg_leave_evidence_rows before update or delete on public.leave_settlements for each row execute function public.fn_leave_evidence_guard();
create trigger trg_leave_evidence_trunc before truncate on public.leave_settlements for each statement execute function public.fn_leave_evidence_guard();
create trigger trg_leave_audit_rows before update or delete on public.leave_account_audit for each row execute function public.fn_leave_evidence_guard();
create trigger trg_leave_audit_trunc before truncate on public.leave_account_audit for each statement execute function public.fn_leave_evidence_guard();

-- 誤結算更正紀錄（追加式、不可變）：原始結算列與每一次更正都永久保留；「目前有效結果」＝最後一次更正的 after（沒有更正＝原始結算）。
-- 只能經 fn_leave_correct 寫入（SECURITY DEFINER）；更新／刪除／TRUNCATE 與員工刪除連動都被擋；unique(settlement_id, seq) 是遺失更新的最後防線。
create table public.leave_settlement_corrections (
  id            text primary key,
  settlement_id text not null references public.leave_settlements(id) on delete restrict,
  emp_id        text not null,               -- 刻意不加 FK：員工資料變動不能影響證據
  year          integer not null,
  seq           integer not null check (seq >= 1),
  op_id         text not null unique,
  reason        text not null check (length(btrim(reason)) between 1 and 500),
  before        jsonb not null,              -- 更正前的有效結果 {disposition,hourly,cashout_hours,carryover_hours,amount}
  after         jsonb not null,              -- 更正後（後端重算）
  delta         jsonb not null,              -- {cashout_hours,carryover_hours,amount}＝after − before（折薪差額僅供管理員自行處理，不連動薪資或金流）
  account_before jsonb not null,
  account_after  jsonb not null,
  used_open_year numeric,                    -- 結轉減少時：下一年度已用時數（可扣回結轉額度的依據）；沒有帳戶變動則為 null
  actor_id      text not null,
  actor_name    text,
  rule_version  text not null,
  created_at    timestamptz not null default now(),
  constraint leave_corr_settlement_seq_key unique (settlement_id, seq)
);
alter table public.leave_settlement_corrections enable row level security;
revoke all on public.leave_settlement_corrections from public, anon, authenticated, service_role;
grant select on public.leave_settlement_corrections to authenticated;
grant select on public.leave_settlement_corrections to service_role;
create policy leave_corr_select on public.leave_settlement_corrections for select to authenticated using ((select is_admin()));
create trigger trg_leave_corr_rows before update or delete on public.leave_settlement_corrections for each row execute function public.fn_leave_evidence_guard();
create trigger trg_leave_corr_trunc before truncate on public.leave_settlement_corrections for each statement execute function public.fn_leave_evidence_guard();

-- 一般角色不再有任何直接寫入 leave_settlements 的權限（TRUNCATE／REFERENCES／TRIGGER 一併收回；只留 select）
revoke all on public.leave_settlements from public, anon, authenticated, service_role;
grant select on public.leave_settlements to authenticated;
grant select on public.leave_settlements to service_role;
drop policy if exists ls_admin on public.leave_settlements;
create policy ls_admin_select on public.leave_settlements for select to authenticated using ((select is_admin()));

-- ── 4. 純函式：與前端 statutoryAnnualLeave／earnedLeaveForYear 等價的移植（計算日期明文化）────────────────
-- 「今天」＝台北日期（前端 calcSeniority 用瀏覽器本地今天，兩者在台灣一致；開窗時把前端的計算日期放進依據，不一致即 STALE）
create or replace function public.fn_leave_today() returns date language sql stable as $function$
  select (now() at time zone 'Asia/Taipei')::date $function$;

create or replace function public.fn_leave_statutory_days(p_hire date, p_today date) returns integer
language plpgsql immutable as $function$
declare v_days integer; v_years integer;
begin
  if p_hire is null then return null; end if;
  v_days := greatest(0, p_today - p_hire);
  v_years := extract(year from p_today)::int - extract(year from p_hire)::int;
  if extract(month from p_today) < extract(month from p_hire)
     or (extract(month from p_today) = extract(month from p_hire) and extract(day from p_today) < extract(day from p_hire)) then
    v_years := v_years - 1;
  end if;
  v_years := greatest(0, v_years);
  if v_days < 182 then return 0; end if;
  if v_days < 365 then return 3; end if;
  if v_years < 2 then return 7; end if;
  if v_years < 3 then return 10; end if;
  if v_years < 5 then return 14; end if;
  if v_years < 10 then return 15; end if;
  return least(30, 15 + (v_years - 9));
end $function$;

-- 結算用「本年新增」：離職年度＝全年應給（法定天數×6h，無到職日用已存值）×當年在職比例，取到 0.5h
create or replace function public.fn_leave_earned_for_year(p_stored numeric, p_hire date, p_resign date, p_year integer, p_today date)
returns numeric language plpgsql immutable as $function$
declare v_stat integer; v_full numeric; v_ys date := make_date(p_year,1,1); v_ye date := make_date(p_year,12,31);
        v_s date; v_e date; v_in integer; v_diy integer;
begin
  if p_resign is null or extract(year from p_resign)::int <> p_year then return coalesce(p_stored,0); end if;
  v_stat := public.fn_leave_statutory_days(p_hire, p_today);
  v_full := case when v_stat is not null then v_stat * 6 else coalesce(p_stored,0) end;
  v_s := case when p_hire is not null and p_hire > v_ys then p_hire else v_ys end;
  v_e := case when p_resign < v_ye then p_resign else v_ye end;
  v_in := greatest(0, (v_e - v_s) + 1);
  v_diy := (v_ye - v_ys) + 1;
  return round(v_full * 2 * least(v_in, v_diy)::numeric / v_diy) / 2;
end $function$;

-- 數值必須是有限數（拒絕 NULL、NaN、±Infinity）；合法零與小數照常通過
create or replace function public.fn_leave_finite(p numeric) returns boolean language sql immutable as $function$
  select p is not null and p <> 'NaN'::numeric and p <> 'Infinity'::numeric and p <> '-Infinity'::numeric $function$;

create or replace function public.fn_leave_normemp(p text) returns text language sql immutable as $function$
  select case coalesce(p,'full_time') when 'fulltime' then 'full_time' when 'parttime' then 'part_time'
    when 'partner' then 'contractor' when 'workstudy' then 'intern' else coalesce(p,'full_time') end $function$;

-- 帳戶所屬（開放）年度：已有結算標記＝標記＋1；否則＝明確初始化的 al_account_year（現有帳戶 2026；新帳戶未初始化為 null＝拒絕）
create or replace function public.fn_leave_open_year(p_settled integer, p_account_year integer) returns integer
language sql immutable as $function$
  select case when p_settled is not null then p_settled + 1 else p_account_year end $function$;

-- ── 5. 共用鎖：特休排班變更與結算／手動調整使用同一把「員工」鎖；多員工一律依 emp_id 排序取鎖，op 鎖永遠最先 ──────
create or replace function public.fn_leave_lock_emp(p_emp text) returns void language sql as $function$
  select pg_advisory_xact_lock(hashtextextended('leave:emp:' || p_emp, 0)) $function$;
create or replace function public.fn_leave_lock_op(p_op text) returns void language sql as $function$
  select pg_advisory_xact_lock(hashtextextended('leave:op:' || p_op, 0)) $function$;
revoke all on function public.fn_leave_lock_emp(text), public.fn_leave_lock_op(text) from public, anon, authenticated, service_role;


-- ── 6. 「特休」排班變更守衛（新增／修改／刪除／改日期／換員工；只看假別＝特休，其他假別與一般排班不動）────────
-- AFTER STATEMENT＋轉換表：整個語句涉及的（員工,年度）先排序、依員工逐一取鎖，再檢查年度是否已封存。
-- 取鎖發生在修改之後也成立：若結算先提交，這裡看到新結算而拒絕並回滾整個語句；若這裡先取得鎖，結算會等到提交後才重算並以 STALE 拒絕過期預覽。
-- 主鍵被改也涵蓋：OLD／NEW 配不上的列視為舊列刪除＋新列新增（同時改主鍵與時數／日期／員工／假別都不能繞過封存）。
create or replace function public.fn_leave_shift_apply(p_pairs text[]) returns void
language plpgsql security definer set search_path to 'public','pg_temp' as $function$
declare r record; v_last text := null;
begin
  for r in select split_part(x,'|',1) as emp, split_part(x,'|',2)::int as yr
             from (select distinct unnest(p_pairs) as x) u order by 1, 2
  loop
    if v_last is distinct from r.emp then perform public.fn_leave_lock_emp(r.emp); v_last := r.emp; end if;
    if exists (select 1 from public.employees e where e.id = r.emp and e.al_settled_year is not null and e.al_settled_year >= r.yr)
       or exists (select 1 from public.leave_settlements l where l.emp_id = r.emp and l.year = r.yr) then
      raise exception 'LEAVE.YEAR_CLOSED: 員工 % 的 % 年度特休已結算封存，不能新增、修改或刪除該年度的特休排班', r.emp, r.yr;
    end if;
  end loop;
end $function$;

create or replace function public.fn_leave_shift_guard_ins() returns trigger
language plpgsql security definer set search_path to 'public','pg_temp' as $function$
begin
  perform public.fn_leave_shift_apply(coalesce((select array_agg(distinct s.emp_id || '|' || extract(year from s.date)::int)
                                                  from nt s where s.leave_type = '特休'), '{}'));
  return null;
end $function$;
create or replace function public.fn_leave_shift_guard_del() returns trigger
language plpgsql security definer set search_path to 'public','pg_temp' as $function$
begin
  perform public.fn_leave_shift_apply(coalesce((select array_agg(distinct s.emp_id || '|' || extract(year from s.date)::int)
                                                  from ot s where s.leave_type = '特休'), '{}'));
  return null;
end $function$;
create or replace function public.fn_leave_shift_guard_upd() returns trigger
language plpgsql security definer set search_path to 'public','pg_temp' as $function$
declare v text[];
begin
  select coalesce(array_agg(distinct p), '{}') into v from (
    select o.emp_id || '|' || extract(year from o.date)::int as p
      from ot o join nt n on n.id = o.id
     where (o.leave_type = '特休' or n.leave_type = '特休')
       and (o.emp_id, o.date, o.leave_type, o.leave_hours) is distinct from (n.emp_id, n.date, n.leave_type, n.leave_hours)
       and o.leave_type = '特休'
    union
    select n.emp_id || '|' || extract(year from n.date)::int
      from ot o join nt n on n.id = o.id
     where (o.leave_type = '特休' or n.leave_type = '特休')
       and (o.emp_id, o.date, o.leave_type, o.leave_hours) is distinct from (n.emp_id, n.date, n.leave_type, n.leave_hours)
       and n.leave_type = '特休'
    union
    -- 主鍵被改（OLD／NEW 以 id 配不上）：視為「舊列刪除＋新列新增」，原員工年度與新員工年度都要檢查
    select o.emp_id || '|' || extract(year from o.date)::int from ot o
     where o.leave_type = '特休' and not exists (select 1 from nt n where n.id = o.id)
    union
    select n.emp_id || '|' || extract(year from n.date)::int from nt n
     where n.leave_type = '特休' and not exists (select 1 from ot o where o.id = n.id)
  ) z;
  perform public.fn_leave_shift_apply(v);
  return null;
end $function$;
-- TRUNCATE 無法逐列比對：只要存在任何結算紀錄或已結算標記（＝有封存年度），清空整張 shifts 一律拒絕（沒有任何封存年度時不影響）。
create or replace function public.fn_leave_shift_guard_trunc() returns trigger
language plpgsql security definer set search_path to 'public','pg_temp' as $function$
begin
  if exists (select 1 from public.leave_settlements) or exists (select 1 from public.employees e where e.al_settled_year is not null) then
    raise exception 'LEAVE.YEAR_CLOSED: 已有特休結算封存的年度，不能清空排班表（TRUNCATE）';
  end if;
  return null;
end $function$;
revoke all on function public.fn_leave_shift_apply(text[]), public.fn_leave_shift_guard_ins(), public.fn_leave_shift_guard_del(),
  public.fn_leave_shift_guard_upd(), public.fn_leave_shift_guard_trunc() from public, anon, authenticated, service_role;
create trigger trg_leave_shift_ins after insert on public.shifts referencing new table as nt for each statement execute function public.fn_leave_shift_guard_ins();
create trigger trg_leave_shift_upd after update on public.shifts referencing old table as ot new table as nt for each statement execute function public.fn_leave_shift_guard_upd();
create trigger trg_leave_shift_del after delete on public.shifts referencing old table as ot for each statement execute function public.fn_leave_shift_guard_del();
create trigger trg_leave_shift_trunc before truncate on public.shifts for each statement execute function public.fn_leave_shift_guard_trunc();

-- ── 7. 員工 al_* 欄位守衛（與既有 fn_employees_guard 並存，不修改它、不擴大它的白名單）──────────────────────
-- 變動 al_carry_hours／al_earned_hours／al_settled_year／al_account_year 必須同時滿足：①交易旗標由本批函式在交易內點亮 ②目前身分不是 API 角色
-- （SECURITY DEFINER 函式內 current_user 是函式擁有者；PostgREST 直接寫入時是 authenticated／anon／service_role）。旗標單獨不構成授權。
create or replace function public.fn_leave_account_guard() returns trigger
language plpgsql set search_path to 'public','pg_temp' as $function$
begin
  if new.al_carry_hours is distinct from old.al_carry_hours
     or new.al_earned_hours is distinct from old.al_earned_hours
     or new.al_settled_year is distinct from old.al_settled_year
     or new.al_account_year is distinct from old.al_account_year then
    if coalesce(current_setting('yugym.leave_ctx', true), '') = '1'
       and current_user not in ('anon','authenticated','service_role','authenticator') then
      return new;
    end if;
    raise exception 'LEAVE.USE_RPC: 特休帳戶（去年結轉／本年新增／帳戶年度／已結算年度）只能由「年度結算」或「特休調整」變更；若是舊頁面或開著舊資料的視窗，請重新整理後再操作';
  end if;
  return new;
end $function$;
revoke all on function public.fn_leave_account_guard() from public, anon, authenticated, service_role;
create trigger trg_leave_account_guard before update on public.employees for each row execute function public.fn_leave_account_guard();

-- ── 8. 呼叫者檢查：維持「在職管理員」（is_admin()＋本人 status=active）；不擴權、不依 hr_settings 開關 ──────────
create or replace function public.fn_leave_assert_admin() returns text
language plpgsql security definer stable set search_path to 'public','pg_temp' as $function$
declare v_id text := public.current_employee_id();
begin
  if auth.uid() is null or v_id is null or not coalesce(public.is_admin(), false)
     or not exists (select 1 from public.employees e where e.id = v_id and e.status::text = 'active') then
    raise exception 'LEAVE.FORBIDDEN: 只有在職管理員可以操作特休結算';
  end if;
  return v_id;
end $function$;
revoke all on function public.fn_leave_assert_admin() from public, anon, authenticated, service_role;

-- ── 9. 單一結算入口 ────────────────────────────────────────────────────────────────────────────────
-- p_basis（開窗時前端看到的完整計算依據）：{year,carry,earned_stored,earned_effective,used,settled_year,account_year,hire_date,resign_date,emp_type,applicable,calc_date}
-- 後端在鎖內重算同一組值，任一不符＝LEAVE.STALE（不寫入、不採用使用者沒確認過的新數字）。
-- 冪等：同 op＋同參數＝回傳首次結果（replayed:true）；同 op＋不同參數（員工／年度／處置／時薪／來源／依據）＝LEAVE.OP_CONFLICT。
-- 數值入參與依據一律須為有限數（拒絕 NaN／±Infinity），並在任何寫入前拒絕；合法零與小數照常。
create or replace function public.fn_leave_settle(p_op_id text, p_emp_id text, p_year integer, p_disposition text,
                                                  p_hourly numeric, p_hourly_source text, p_basis jsonb)
returns jsonb language plpgsql security definer set search_path to 'public','pg_temp' as $function$
declare
  v_actor text; v_actor_name text; e record; v_old record; v_today date;
  v_cb jsonb; v_bb jsonb; v_params jsonb; k text; v_diff text[] := '{}';
  v_open integer; v_etype text; v_applic boolean; v_used numeric; v_eff numeric; v_resigned boolean;
  v_carry numeric; v_cr numeric; v_er numeric; v_disp text; v_cashh numeric; v_fwd numeric; v_amt numeric;
  v_sid text; v_pre jsonb; v_post jsonb; v_res jsonb; v_prev text;
begin
  if p_op_id is null or length(p_op_id) < 8 or p_emp_id is null or p_year is null or p_year < 2000 or p_year > 2200
     or not public.fn_leave_finite(p_hourly) or p_hourly < 0 or p_hourly > 1000000
     or p_basis is null or jsonb_typeof(p_basis) <> 'object' then
    raise exception 'LEAVE.BAD_ARGS: 結算參數不完整或不是有效的有限數值';
  end if;
  begin
    v_cb := jsonb_build_object(
      'year', (p_basis->>'year')::int, 'carry', (p_basis->>'carry')::numeric, 'earned_stored', (p_basis->>'earned_stored')::numeric,
      'earned_effective', (p_basis->>'earned_effective')::numeric, 'used', (p_basis->>'used')::numeric,
      'settled_year', nullif(p_basis->>'settled_year','')::int, 'account_year', nullif(p_basis->>'account_year','')::int,
      'hire_date', nullif(p_basis->>'hire_date',''), 'resign_date', nullif(p_basis->>'resign_date',''), 'emp_type', p_basis->>'emp_type',
      'applicable', (p_basis->>'applicable')::boolean, 'calc_date', p_basis->>'calc_date');
  exception when others then
    raise exception 'LEAVE.BAD_ARGS: 計算依據的格式不正確';
  end;
  if not (public.fn_leave_finite((v_cb->>'carry')::numeric) and public.fn_leave_finite((v_cb->>'earned_stored')::numeric)
          and public.fn_leave_finite((v_cb->>'earned_effective')::numeric) and public.fn_leave_finite((v_cb->>'used')::numeric)) then
    raise exception 'LEAVE.BAD_ARGS: 計算依據含非有限數值（NaN／Infinity）';
  end if;
  perform public.fn_leave_assert_admin();                    -- 先擋（不取鎖）
  perform public.fn_leave_lock_op(p_op_id);                  -- 鎖順序：op → 員工（特休排班守衛只取員工鎖）
  perform public.fn_leave_lock_emp(p_emp_id);
  v_actor := public.fn_leave_assert_admin();                 -- 等到鎖之後重驗身分與權限（重放前也驗）
  select name into v_actor_name from public.employees where id = v_actor;
  v_today := public.fn_leave_today();
  v_params := jsonb_build_object('emp', p_emp_id, 'year', p_year, 'disp', p_disposition, 'hourly', p_hourly,
                                 'hsrc', p_hourly_source, 'basis', v_cb);
  select * into v_old from public.leave_account_audit where op_id = p_op_id;
  if found then
    if v_old.kind = 'settle' and v_old.params = v_params then
      return v_old.result || jsonb_build_object('replayed', true);     -- 重放：原樣回首次結果，不重算、不改寫
    end if;
    raise exception 'LEAVE.OP_CONFLICT: 同一個操作碼已用在不同的結算參數，未覆寫既有結果';
  end if;

  select * into e from public.employees where id = p_emp_id for update;
  if not found then raise exception 'LEAVE.NOT_FOUND: 找不到員工'; end if;
  if not (public.fn_leave_finite(e.al_carry_hours) and public.fn_leave_finite(e.al_earned_hours)) then
    raise exception 'LEAVE.BAD_DATA: 員工特休帳戶含非有限數值，已停止（請人工處理，系統不自動修復）';
  end if;
  v_etype := public.fn_leave_normemp(e.employment_type::text);
  v_applic := v_etype <> 'contractor';
  if e.role::text = 'front_desk' or e.invite_status is not distinct from 'pending' or not v_applic then
    raise exception 'LEAVE.NOT_APPLICABLE: 此身分不適用特休結算';
  end if;
  if exists (select 1 from public.leave_settlements where emp_id = p_emp_id and year = p_year) then
    raise exception 'LEAVE.ALREADY_SETTLED: % 年度已結算（若帳戶標記與結算紀錄不一致，請停止並交人工處理，系統不自動修復）', p_year;
  end if;
  v_open := public.fn_leave_open_year(e.al_settled_year, e.al_account_year);
  if v_open is null then
    raise exception 'LEAVE.ACCOUNT_UNINIT: 這個帳戶的所屬年度尚未初始化，請先在「特休調整」明確選定年度';
  end if;
  if e.resign_date is not null and extract(year from e.resign_date)::int < v_open then
    raise exception 'LEAVE.AFTER_RESIGN: 離職年度之後沒有可結算的年度';
  end if;
  if p_year <> v_open then
    raise exception using message = 'LEAVE.YEAR_NOT_NEXT: 結算年度必須是帳戶目前所屬年度', detail = jsonb_build_object('expected', v_open)::text;
  end if;
  if not ((e.resign_date is not null and extract(year from e.resign_date)::int = p_year and e.resign_date <= v_today)
          or v_today >= make_date(p_year + 1, 1, 1)) then
    raise exception 'LEAVE.YEAR_NOT_ENDED: % 年度尚未結束（離職者須離職日已到）', p_year;
  end if;

  -- 逐筆檢查：負數或非有限（NaN／±Infinity）的特休時數不得與正常時數互相抵銷（NULL 視為 0，與既有算法相同）；異常資料停止、不自動修復
  if exists (select 1 from public.shifts s where s.emp_id = p_emp_id and extract(year from s.date)::int = p_year and s.leave_type = '特休'
               and s.leave_hours is not null and (not public.fn_leave_finite(s.leave_hours) or s.leave_hours < 0)) then
    raise exception 'LEAVE.BAD_DATA: 該年度特休排班含負數或非有限時數，已停止（請人工處理）';
  end if;
  v_used := coalesce((select sum(coalesce(s.leave_hours, 0)) from public.shifts s
                       where s.emp_id = p_emp_id and extract(year from s.date)::int = p_year and s.leave_type = '特休'), 0);
  if not public.fn_leave_finite(v_used) then
    raise exception 'LEAVE.BAD_DATA: 該年度特休排班含非有限時數，已停止（請人工處理）';
  end if;
  v_eff := public.fn_leave_earned_for_year(e.al_earned_hours, e.hire_date, e.resign_date, p_year, v_today);
  v_bb := jsonb_build_object(
    'year', p_year, 'carry', e.al_carry_hours, 'earned_stored', e.al_earned_hours, 'earned_effective', v_eff, 'used', v_used,
    'settled_year', e.al_settled_year, 'account_year', e.al_account_year, 'hire_date', e.hire_date::text, 'resign_date', e.resign_date::text,
    'emp_type', v_etype, 'applicable', v_applic, 'calc_date', v_today::text);
  for k in select jsonb_object_keys(v_bb) loop
    if (v_bb->k) is distinct from (v_cb->k) then v_diff := v_diff || k; end if;
  end loop;
  if array_length(v_diff, 1) > 0 then
    raise exception using message = 'LEAVE.STALE: 開窗後計算依據已變動，請重新整理再結算',
      detail = jsonb_build_object('diff', to_jsonb(v_diff), 'basis', v_bb)::text;
  end if;

  v_resigned := e.resign_date is not null and extract(year from e.resign_date)::int = p_year;
  v_carry := e.al_carry_hours;
  v_cr := greatest(v_carry - least(v_used, v_carry), 0);                 -- FIFO：先扣去年結轉
  v_er := greatest(v_eff - greatest(v_used - v_carry, 0), 0);
  if v_er <= 0 then v_disp := 'none_needed';
  elsif v_resigned then v_disp := 'cash';                               -- 離職一律折薪、不可結轉
  elsif p_disposition in ('carry','cash') then v_disp := p_disposition;
  else raise exception 'LEAVE.BAD_DISPOSITION: 請選擇本年新增剩餘的處理方式';
  end if;
  if p_disposition is distinct from v_disp then
    raise exception 'LEAVE.BAD_DISPOSITION: 處理方式與後端核算不符（應為 %）', v_disp;
  end if;
  v_cashh := v_cr + case when v_disp = 'cash' then v_er else 0 end;
  v_fwd := case when v_disp = 'carry' then v_er else 0 end;
  v_amt := round(v_cr * p_hourly) + case when v_disp = 'cash' then round(v_er * p_hourly) else 0 end;   -- 兩段各自四捨五入再相加（與現行前端一致）

  v_pre := jsonb_build_object('al_carry_hours', e.al_carry_hours, 'al_earned_hours', e.al_earned_hours, 'al_settled_year', e.al_settled_year, 'al_account_year', e.al_account_year);
  v_post := jsonb_build_object('al_carry_hours', v_fwd, 'al_earned_hours', 0, 'al_settled_year', p_year, 'al_account_year', e.al_account_year);
  v_sid := 'lvst-' || replace(gen_random_uuid()::text, '-', '');
  insert into public.leave_settlements(id, emp_id, year, carry_hours, earned_hours, used_hours, cashout_hours, carryover_hours,
      settled_date, operator, note, carry_remain, earned_remain, earned_disposition, cashout_hourly, cashout_amount, hourly_source,
      basis, op_id, actor_id, rule_version, pre_state, post_state)
    values (v_sid, p_emp_id, p_year, v_carry, v_eff, v_used, v_cashh, v_fwd, v_today, v_actor_name, null, v_cr, v_er, v_disp,
      p_hourly, v_amt, p_hourly_source, v_bb, p_op_id, v_actor, 'leave-settle-v1', v_pre, v_post);
  v_prev := coalesce(current_setting('yugym.leave_ctx', true), '');       -- 保存呼叫前的旗標，結束後還原（不假設呼叫前是空的；巢狀呼叫不會被清掉）
  perform set_config('yugym.leave_ctx', '1', true);
  update public.employees set al_carry_hours = v_fwd, al_earned_hours = 0, al_settled_year = p_year where id = p_emp_id;
  perform set_config('yugym.leave_ctx', v_prev, true);
  v_res := jsonb_build_object('ok', true, 'settlement_id', v_sid, 'emp_id', p_emp_id, 'year', p_year, 'next_year', p_year + 1,
    'carry_in', v_carry, 'earned_granted', v_eff, 'used', v_used, 'carry_remain', v_cr, 'earned_remain', v_er,
    'disposition', v_disp, 'carry_forward', v_fwd, 'cashout_hours', v_cashh, 'hourly', p_hourly, 'amount', v_amt,
    'account_after', v_post);
  insert into public.leave_account_audit(id, op_id, kind, emp_id, year, params, result, before, after, actor_id, actor_name)
    values ('lac-' || replace(gen_random_uuid()::text, '-', ''), p_op_id, 'settle', p_emp_id, p_year, v_params, v_res, v_pre, v_post, v_actor, v_actor_name);
  return v_res || jsonb_build_object('replayed', false);
end $function$;

-- ── 10. 受控手動調整＋帳戶年度初始化（取代「完整員工 upsert 寫 al_*」；兩個舊編輯入口共用）──────────────────────
-- 只更新 al_carry_hours／al_earned_hours（以及「未初始化帳戶」的 al_account_year）；帶期望版本，與結算共用鎖與年度規則。
-- 未初始化帳戶（al_account_year 與 al_settled_year 皆 null）必須帶 p_init_year（2026～今年）明確選定所屬年度，否則 LEAVE.ACCOUNT_UNINIT；
-- 已初始化帳戶不得再帶 p_init_year（LEAVE.ALREADY_INIT）。不是結算入口：不寫結算列、不改 al_settled_year。
-- p_expect：{carry, earned, settled_year, account_year}（開窗時看到的值）。
create or replace function public.fn_leave_adjust(p_op_id text, p_emp_id text, p_carry numeric, p_earned numeric, p_expect jsonb, p_init_year integer default null)
returns jsonb language plpgsql security definer set search_path to 'public','pg_temp' as $function$
declare
  v_actor text; v_actor_name text; e record; v_old record; v_params jsonb; v_ce jsonb; v_be jsonb;
  v_pre jsonb; v_post jsonb; v_res jsonb; v_year integer; v_ay integer; v_this_year integer; v_prev text;
begin
  if p_op_id is null or length(p_op_id) < 8 or p_emp_id is null
     or not public.fn_leave_finite(p_carry) or not public.fn_leave_finite(p_earned) or p_carry < 0 or p_earned < 0 or p_carry > 100000 or p_earned > 100000
     or p_expect is null or jsonb_typeof(p_expect) <> 'object' then
    raise exception 'LEAVE.BAD_ARGS: 調整參數不完整、為負數，或不是有效的有限數值';
  end if;
  begin
    v_ce := jsonb_build_object('carry', (p_expect->>'carry')::numeric, 'earned', (p_expect->>'earned')::numeric,
                               'settled_year', nullif(p_expect->>'settled_year','')::int, 'account_year', nullif(p_expect->>'account_year','')::int);
  exception when others then
    raise exception 'LEAVE.BAD_ARGS: 期望版本的格式不正確';
  end;
  if not (public.fn_leave_finite((v_ce->>'carry')::numeric) and public.fn_leave_finite((v_ce->>'earned')::numeric)) then
    raise exception 'LEAVE.BAD_ARGS: 期望版本含非有限數值';
  end if;
  perform public.fn_leave_assert_admin();
  perform public.fn_leave_lock_op(p_op_id);
  perform public.fn_leave_lock_emp(p_emp_id);
  v_actor := public.fn_leave_assert_admin();
  select name into v_actor_name from public.employees where id = v_actor;
  v_params := jsonb_build_object('emp', p_emp_id, 'carry', p_carry, 'earned', p_earned, 'expect', v_ce, 'init_year', p_init_year);
  select * into v_old from public.leave_account_audit where op_id = p_op_id;
  if found then
    if v_old.kind = 'adjust' and v_old.params = v_params then return v_old.result || jsonb_build_object('replayed', true); end if;
    raise exception 'LEAVE.OP_CONFLICT: 同一個操作碼已用在不同的調整參數，未覆寫既有結果';
  end if;
  select * into e from public.employees where id = p_emp_id for update;
  if not found then raise exception 'LEAVE.NOT_FOUND: 找不到員工'; end if;
  if e.role::text = 'front_desk' or e.invite_status is not distinct from 'pending'
     or public.fn_leave_normemp(e.employment_type::text) = 'contractor' then
    raise exception 'LEAVE.NOT_APPLICABLE: 此身分不適用特休';
  end if;
  if not (public.fn_leave_finite(e.al_carry_hours) and public.fn_leave_finite(e.al_earned_hours)) then
    raise exception 'LEAVE.BAD_DATA: 員工特休帳戶含非有限數值，已停止（請人工處理，系統不自動修復）';
  end if;
  v_be := jsonb_build_object('carry', e.al_carry_hours, 'earned', e.al_earned_hours, 'settled_year', e.al_settled_year, 'account_year', e.al_account_year);
  if v_be <> v_ce then
    raise exception using message = 'LEAVE.STALE: 特休帳戶在你開窗後已變動，請重新整理再調整', detail = jsonb_build_object('basis', v_be)::text;
  end if;
  v_this_year := extract(year from public.fn_leave_today())::int;
  if e.al_account_year is null and e.al_settled_year is null then
    if p_init_year is null then
      raise exception 'LEAVE.ACCOUNT_UNINIT: 這個帳戶的所屬年度尚未初始化，必須明確選定年度（未確認不會寫入）';
    end if;
    if p_init_year < 2026 or p_init_year > v_this_year then
      raise exception 'LEAVE.BAD_ARGS: 帳戶年度必須介於 2026 與今年（%）之間', v_this_year;
    end if;
    v_ay := p_init_year;
  else
    if p_init_year is not null then raise exception 'LEAVE.ALREADY_INIT: 帳戶年度已經初始化，不能再更改'; end if;
    v_ay := e.al_account_year;
  end if;
  v_year := public.fn_leave_open_year(e.al_settled_year, v_ay);
  if e.resign_date is not null and extract(year from e.resign_date)::int < v_year then
    raise exception 'LEAVE.ADJUST_CLOSED: 已離職且離職年度已結算，不能再調整特休';
  end if;
  v_pre := jsonb_build_object('al_carry_hours', e.al_carry_hours, 'al_earned_hours', e.al_earned_hours, 'al_settled_year', e.al_settled_year, 'al_account_year', e.al_account_year);
  v_post := jsonb_build_object('al_carry_hours', p_carry, 'al_earned_hours', p_earned, 'al_settled_year', e.al_settled_year, 'al_account_year', v_ay);
  v_prev := coalesce(current_setting('yugym.leave_ctx', true), '');
  perform set_config('yugym.leave_ctx', '1', true);
  update public.employees set al_carry_hours = p_carry, al_earned_hours = p_earned, al_account_year = v_ay where id = p_emp_id;
  perform set_config('yugym.leave_ctx', v_prev, true);
  v_res := jsonb_build_object('ok', true, 'emp_id', p_emp_id, 'year', v_year, 'initialized', e.al_account_year is null and e.al_settled_year is null, 'account_after', v_post);
  insert into public.leave_account_audit(id, op_id, kind, emp_id, year, params, result, before, after, actor_id, actor_name)
    values ('lac-' || replace(gen_random_uuid()::text, '-', ''), p_op_id, 'adjust', p_emp_id, v_year, v_params, v_res, v_pre, v_post, v_actor, v_actor_name);
  return v_res || jsonb_build_object('replayed', false);
end $function$;

-- ── 11. 誤結算更正（追加式；只允許更正「本年新增剩餘的結轉／折薪選擇」與「折薪時薪」）─────────────────────────
-- 規則（業主確認）：僅在職管理員；只能更正該員工「最近一次」結算；允許多次（每次都留紀錄）；更正原因必填；不得造成特休負餘額；
--   已使用的結轉時數不得被錯誤扣回；折薪已發放仍可更正（顯示差額，由管理員自行處理，不連動薪資或金流）；原始結算與年度封存不被破壞；
--   離職與「去年結轉剩餘一律折薪」規則不變；舊格式結算列（沒有新欄位）不可更正。
-- 後端自行重算：去年結轉剩餘（carry_remain）與本年新增剩餘（earned_remain）取自原始結算列（不可變）；時數／金額＝與結算相同的規則
--   （折薪時數＝去年結轉剩餘＋〔選折薪時〕本年新增剩餘；金額＝round(去年結轉剩餘×時薪)＋round(〔折薪時〕新增剩餘×時薪)，兩段各自四捨五入再相加）。
-- 差額＝本次結果 − 「最近有效結果」（上一次更正的 after；沒有更正＝原始結算）。結轉差額會同步改員工目前的 al_carry_hours（相對變動，保留之後的手動調整）。
-- 結轉減少（結轉→折薪）的可扣回額度：下一年度已用特休先扣結轉（FIFO，與帳戶算法相同）；只有「結轉剩餘未被已用時數用掉」的部分可扣回。
--   不得只看總餘額（那會讓已用掉的結轉被改由本年新增補上＝挪用本年新增）：新結轉必須仍 ≥ 已用的結轉部分，否則 LEAVE.CORRECT_CARRY_USED。
-- 不解除封存、不推進 al_settled_year、不新增結算列。與結算／調整／排班守衛同一把員工鎖（鎖順序：op → 員工）；更正列、帳戶更新、稽核在同一交易。
-- p_expect（開窗時看到的版本）：{seq, disposition, hourly, carry, earned, settled_year, account_year}；任一不符＝LEAVE.STALE（不寫入）。
-- 冪等：同 op＋同參數＝回傳首次結果（replayed:true）；同 op＋不同參數（結算／處置／時薪／原因／期望版本）＝LEAVE.OP_CONFLICT。
create or replace function public.fn_leave_correct(p_op_id text, p_settlement_id text, p_disposition text, p_hourly numeric, p_reason text, p_expect jsonb)
returns jsonb language plpgsql security definer set search_path to 'public','pg_temp' as $function$
declare
  v_actor text; v_actor_name text; e record; s record; v_old record; v_last record; v_emp text; v_reason text;
  v_params jsonb; v_ce jsonb; v_be jsonb; v_seq integer := 0; v_rd text; v_resigned boolean;
  v_edisp text; v_ehourly numeric; v_ecash numeric; v_efwd numeric; v_eamt numeric;
  v_disp text; v_cashh numeric; v_fwd numeric; v_amt numeric; v_dcash numeric; v_dfwd numeric; v_damt numeric;
  v_used numeric := null; v_open integer; v_cused numeric; v_reducible numeric;
  v_pre jsonb; v_post jsonb; v_before jsonb; v_after jsonb; v_delta jsonb; v_cid text; v_res jsonb; v_prev text; v_bad boolean;
begin
  v_reason := btrim(coalesce(p_reason, ''));
  if p_op_id is null or length(p_op_id) < 8 or p_settlement_id is null or p_disposition is null or p_disposition not in ('carry','cash','none_needed')
     or not public.fn_leave_finite(p_hourly) or p_hourly < 0 or p_hourly > 1000000
     or p_expect is null or jsonb_typeof(p_expect) <> 'object' then
    raise exception 'LEAVE.BAD_ARGS: 更正參數不完整，或時薪不是有效的有限數值';
  end if;
  if length(v_reason) < 1 or length(v_reason) > 500 then
    raise exception 'LEAVE.CORRECT_REASON: 更正原因必填（1～500 字）';
  end if;
  begin
    v_ce := jsonb_build_object('seq', (p_expect->>'seq')::int, 'disposition', p_expect->>'disposition', 'hourly', (p_expect->>'hourly')::numeric,
                               'carry', (p_expect->>'carry')::numeric, 'earned', (p_expect->>'earned')::numeric,
                               'settled_year', nullif(p_expect->>'settled_year','')::int, 'account_year', nullif(p_expect->>'account_year','')::int);
  exception when others then
    raise exception 'LEAVE.BAD_ARGS: 期望版本的格式不正確';
  end;
  if not (public.fn_leave_finite((v_ce->>'hourly')::numeric) and public.fn_leave_finite((v_ce->>'carry')::numeric) and public.fn_leave_finite((v_ce->>'earned')::numeric)) then
    raise exception 'LEAVE.BAD_ARGS: 期望版本含非有限數值';
  end if;
  perform public.fn_leave_assert_admin();                       -- 先擋（不取鎖）
  select emp_id into v_emp from public.leave_settlements where id = p_settlement_id;     -- 結算列不可變，鎖前讀取只為了知道要鎖哪位員工
  if v_emp is null then raise exception 'LEAVE.NOT_FOUND: 找不到這筆結算'; end if;
  perform public.fn_leave_lock_op(p_op_id);                     -- 鎖順序：op → 員工
  perform public.fn_leave_lock_emp(v_emp);
  v_actor := public.fn_leave_assert_admin();                    -- 等到鎖之後重驗身分與權限（重放前也驗）
  select name into v_actor_name from public.employees where id = v_actor;
  v_params := jsonb_build_object('settlement', p_settlement_id, 'disp', p_disposition, 'hourly', p_hourly, 'reason', v_reason, 'expect', v_ce);
  select * into v_old from public.leave_account_audit where op_id = p_op_id;
  if found then
    if v_old.kind = 'correct' and v_old.params = v_params then return v_old.result || jsonb_build_object('replayed', true); end if;
    raise exception 'LEAVE.OP_CONFLICT: 同一個操作碼已用在不同的更正參數，未覆寫既有結果';
  end if;

  select * into e from public.employees where id = v_emp for update;
  if not found then raise exception 'LEAVE.NOT_FOUND: 找不到員工'; end if;
  select * into s from public.leave_settlements where id = p_settlement_id;
  if s.carry_remain is null or s.earned_remain is null or s.earned_disposition is null or s.cashout_hourly is null
     or s.cashout_amount is null or s.basis is null or s.pre_state is null then
    raise exception 'LEAVE.CORRECT_LEGACY: 這是舊格式的結算紀錄（沒有完整的結算依據），不能更正';
  end if;
  if not (public.fn_leave_finite(s.carry_remain) and public.fn_leave_finite(s.earned_remain) and public.fn_leave_finite(s.cashout_hours)
          and public.fn_leave_finite(s.carryover_hours) and public.fn_leave_finite(s.cashout_hourly) and public.fn_leave_finite(s.cashout_amount)
          and public.fn_leave_finite(e.al_carry_hours) and public.fn_leave_finite(e.al_earned_hours)) then
    raise exception 'LEAVE.BAD_DATA: 結算紀錄或員工特休帳戶含非有限數值，已停止（請人工處理，系統不自動修復）';
  end if;
  -- 異常資料一律停止（不自動修復）：負數、結算紀錄內部不一致、帳戶年度不一致
  if e.al_carry_hours < 0 or e.al_earned_hours < 0 then
    raise exception 'LEAVE.BAD_DATA: 員工特休帳戶含負數，已停止（請人工處理，系統不自動修復）';
  end if;
  -- （PL/pgSQL 的 IF 條件裡不能直接放含 THEN 的 CASE，所以先算成布林再判斷）
  v_bad := s.carry_remain < 0 or s.earned_remain < 0 or s.cashout_hours < 0 or s.carryover_hours < 0 or s.cashout_hourly < 0 or s.cashout_amount < 0
     or s.earned_disposition not in ('carry','cash','none_needed')
     or s.cashout_hours <> s.carry_remain + case when s.earned_disposition = 'cash' then s.earned_remain else 0 end
     or s.carryover_hours <> case when s.earned_disposition = 'carry' then s.earned_remain else 0 end
     or s.cashout_amount <> round(s.carry_remain * s.cashout_hourly) + case when s.earned_disposition = 'cash' then round(s.earned_remain * s.cashout_hourly) else 0 end;
  if v_bad then
    raise exception 'LEAVE.BAD_DATA: 原始結算紀錄的剩餘／時數／金額不一致或含負數，已停止（請人工處理，系統不自動修復）';
  end if;
  if e.al_account_year is null or e.al_account_year > s.year then
    raise exception 'LEAVE.BAD_DATA: 員工帳戶年度與結算年度不一致，已停止（請人工處理）';
  end if;
  if e.al_settled_year is distinct from s.year
     or exists (select 1 from public.leave_settlements l where l.emp_id = v_emp and l.year > s.year) then
    raise exception 'LEAVE.CORRECT_NOT_LATEST: 只能更正該員工最近一次的結算（目前帳戶已結算到 % 年度）', e.al_settled_year;
  end if;

  -- 最近有效結果：最後一次更正的 after；沒有更正＝原始結算
  select * into v_last from public.leave_settlement_corrections where settlement_id = s.id order by seq desc limit 1;
  if found then
    v_seq := v_last.seq; v_edisp := v_last.after->>'disposition'; v_ehourly := (v_last.after->>'hourly')::numeric;
    v_ecash := (v_last.after->>'cashout_hours')::numeric; v_efwd := (v_last.after->>'carryover_hours')::numeric; v_eamt := (v_last.after->>'amount')::numeric;
    -- 有效結果（上一次更正）也必須有限、非負、且與原始剩餘一致，否則停止
    v_bad := not (public.fn_leave_finite(v_ehourly) and public.fn_leave_finite(v_ecash) and public.fn_leave_finite(v_efwd) and public.fn_leave_finite(v_eamt))
       or v_ehourly < 0 or v_ecash < 0 or v_efwd < 0 or v_eamt < 0 or v_edisp not in ('carry','cash','none_needed')
       or v_ecash <> s.carry_remain + case when v_edisp = 'cash' then s.earned_remain else 0 end
       or v_efwd <> case when v_edisp = 'carry' then s.earned_remain else 0 end
       or v_eamt <> round(s.carry_remain * v_ehourly) + case when v_edisp = 'cash' then round(s.earned_remain * v_ehourly) else 0 end;
    if v_bad then
      raise exception 'LEAVE.BAD_DATA: 上一次更正的有效結果不一致或含負數／非有限值，已停止（請人工處理）';
    end if;
  else
    v_edisp := s.earned_disposition; v_ehourly := s.cashout_hourly; v_ecash := s.cashout_hours; v_efwd := s.carryover_hours; v_eamt := s.cashout_amount;
  end if;
  v_be := jsonb_build_object('seq', v_seq, 'disposition', v_edisp, 'hourly', v_ehourly, 'carry', e.al_carry_hours, 'earned', e.al_earned_hours,
                             'settled_year', e.al_settled_year, 'account_year', e.al_account_year);
  if v_be <> v_ce then
    raise exception using message = 'LEAVE.STALE: 結算或帳戶在你開窗後已變動，請重新整理再更正', detail = jsonb_build_object('basis', v_be)::text;
  end if;

  -- 處置規則（與結算相同）：本年新增剩餘 ≤ 0＝none_needed；離職年度一律折薪；其餘只能 carry／cash。離職判定取自「結算當時保存的依據」，不看之後可變的員工資料。
  v_rd := s.basis->>'resign_date';
  v_resigned := v_rd is not null and v_rd <> '' and extract(year from v_rd::date)::int = s.year;
  if s.earned_remain <= 0 then v_disp := 'none_needed';
  elsif v_resigned then v_disp := 'cash';
  elsif p_disposition in ('carry','cash') then v_disp := p_disposition;
  else raise exception 'LEAVE.BAD_DISPOSITION: 請選擇本年新增剩餘的處理方式';
  end if;
  if p_disposition is distinct from v_disp then
    raise exception 'LEAVE.BAD_DISPOSITION: 處理方式與規則不符（應為 %）', v_disp;
  end if;
  if v_disp = v_edisp and p_hourly = v_ehourly then
    raise exception 'LEAVE.CORRECT_NOOP: 處理方式與時薪都沒有實質變更，不產生更正紀錄';
  end if;

  v_cashh := s.carry_remain + case when v_disp = 'cash' then s.earned_remain else 0 end;
  v_fwd := case when v_disp = 'carry' then s.earned_remain else 0 end;
  v_amt := round(s.carry_remain * p_hourly) + case when v_disp = 'cash' then round(s.earned_remain * p_hourly) else 0 end;   -- 兩段各自四捨五入再相加
  v_dcash := v_cashh - v_ecash; v_dfwd := v_fwd - v_efwd; v_damt := v_amt - v_eamt;

  v_pre := jsonb_build_object('al_carry_hours', e.al_carry_hours, 'al_earned_hours', e.al_earned_hours, 'al_settled_year', e.al_settled_year, 'al_account_year', e.al_account_year);
  v_post := v_pre;
  if v_dfwd < 0 then
    -- 結轉→折薪：只可扣回「下一年度尚未被已用特休用掉」的結轉；不得挪用本年新增補上
    v_open := s.year + 1;
    -- 逐筆檢查：負數或非有限的特休時數不得與正常時數互相抵銷（NULL 視為 0，與結算相同）
    if exists (select 1 from public.shifts sh where sh.emp_id = v_emp and extract(year from sh.date)::int = v_open and sh.leave_type = '特休'
                 and sh.leave_hours is not null and (not public.fn_leave_finite(sh.leave_hours) or sh.leave_hours < 0)) then
      raise exception 'LEAVE.BAD_DATA: % 年度特休排班含負數或非有限時數，無法判斷結轉已使用時數，已停止（請人工處理）', v_open;
    end if;
    v_used := coalesce((select sum(coalesce(sh.leave_hours, 0)) from public.shifts sh
                         where sh.emp_id = v_emp and extract(year from sh.date)::int = v_open and sh.leave_type = '特休'), 0);
    if not public.fn_leave_finite(v_used) then
      raise exception 'LEAVE.BAD_DATA: % 年度特休排班含非有限時數，無法判斷結轉已使用時數，已停止（請人工處理）', v_open;
    end if;
    v_cused := least(v_used, e.al_carry_hours);                      -- FIFO：已用時數先扣結轉
    v_reducible := greatest(e.al_carry_hours - v_cused, 0);
    if -v_dfwd > v_reducible then
      raise exception using message = 'LEAVE.CORRECT_CARRY_USED: 這些結轉時數已被 ' || v_open || ' 年度的特休使用，不能扣回（可扣回 ' || v_reducible || ' 小時，需扣回 ' || (-v_dfwd) || ' 小時）',
        detail = jsonb_build_object('reducible', v_reducible, 'needed', -v_dfwd, 'used_open_year', v_used, 'carry', e.al_carry_hours)::text;
    end if;
  end if;
  if e.al_carry_hours + v_dfwd < 0 then      -- 最後防線：更正後結轉不得為負數（正常資料下已被可扣回額度擋下）
    raise exception 'LEAVE.BAD_DATA: 更正後帳戶結轉會是負數，已停止（請人工處理）';
  end if;
  if v_dfwd <> 0 then
    v_post := jsonb_set(v_post, '{al_carry_hours}', to_jsonb(e.al_carry_hours + v_dfwd));
  end if;

  v_before := jsonb_build_object('disposition', v_edisp, 'hourly', v_ehourly, 'cashout_hours', v_ecash, 'carryover_hours', v_efwd, 'amount', v_eamt);
  v_after  := jsonb_build_object('disposition', v_disp, 'hourly', p_hourly, 'cashout_hours', v_cashh, 'carryover_hours', v_fwd, 'amount', v_amt);
  v_delta  := jsonb_build_object('cashout_hours', v_dcash, 'carryover_hours', v_dfwd, 'amount', v_damt);
  v_cid := 'lcr-' || replace(gen_random_uuid()::text, '-', '');
  insert into public.leave_settlement_corrections(id, settlement_id, emp_id, year, seq, op_id, reason, before, after, delta,
      account_before, account_after, used_open_year, actor_id, actor_name, rule_version)
    values (v_cid, s.id, v_emp, s.year, v_seq + 1, p_op_id, v_reason, v_before, v_after, v_delta, v_pre, v_post, v_used, v_actor, v_actor_name, 'leave-correct-v1');
  if v_dfwd <> 0 then
    v_prev := coalesce(current_setting('yugym.leave_ctx', true), '');
    perform set_config('yugym.leave_ctx', '1', true);
    update public.employees set al_carry_hours = e.al_carry_hours + v_dfwd where id = v_emp;
    perform set_config('yugym.leave_ctx', v_prev, true);
  end if;
  v_res := jsonb_build_object('ok', true, 'correction_id', v_cid, 'seq', v_seq + 1, 'settlement_id', s.id, 'emp_id', v_emp, 'year', s.year,
    'before', v_before, 'after', v_after, 'delta', v_delta, 'account_before', v_pre, 'account_after', v_post, 'used_open_year', v_used,
    'note', '折薪差額僅供管理員自行處理，不會連動薪資或金流');
  insert into public.leave_account_audit(id, op_id, kind, emp_id, year, params, result, before, after, actor_id, actor_name)
    values ('lac-' || replace(gen_random_uuid()::text, '-', ''), p_op_id, 'correct', v_emp, s.year, v_params, v_res, v_pre, v_post, v_actor, v_actor_name);
  return v_res || jsonb_build_object('replayed', false);
end $function$;

revoke all on function public.fn_leave_today(), public.fn_leave_statutory_days(date,date), public.fn_leave_finite(numeric),
  public.fn_leave_earned_for_year(numeric,date,date,integer,date), public.fn_leave_normemp(text), public.fn_leave_open_year(integer,integer)
  from public, anon, authenticated, service_role;
revoke all on function public.fn_leave_settle(text,text,integer,text,numeric,text,jsonb),
  public.fn_leave_adjust(text,text,numeric,numeric,jsonb,integer),
  public.fn_leave_correct(text,text,text,numeric,text,jsonb) from public, anon, authenticated, service_role;
grant execute on function public.fn_leave_settle(text,text,integer,text,numeric,text,jsonb) to authenticated;
grant execute on function public.fn_leave_adjust(text,text,numeric,numeric,jsonb,integer) to authenticated;
grant execute on function public.fn_leave_correct(text,text,text,numeric,text,jsonb) to authenticated;

commit;
