-- 只給測試庫：PR #7 真機點驗（本輪識別碼 pr7rd-r4-20261221）。會提交、留著給真機點；點驗完先跑 preview_cleanup_test.sql，再跑 cleanup_test.sql。
-- 做的事：
--   1. 建本輪紀錄 _vwh_rd_run、可清理清單 _vwh_rd_ids、待核對清單 _vwh_rd_candidates（都不開放給 anon/authenticated）。
--   2. 可清理清單只收兩種，每筆都帶快照（預約整列＋它的扣堂紀錄）：
--      seed：本輪放的 14 筆占位。存快照前先逐筆比對原日期、時段、台號、類別、教練、會員、備註、狀態、長度，全部對才存。
--      approved：測試帳號在點驗中新增、而且有人用 approve_test.sql 核准的確切 ID，快照在核准時存。
--      備註文字不會讓任何預約進可清理清單。
--   3. bookings 上的觸發器只做記錄、不改欄位：點驗日（12/29）或兩個測試帳號新增的預約，連同建立時快照和建立者，只進待核對清單。
--   4. 清理只刪可清理清單裡「現在整列和快照一模一樣、扣堂紀錄也和快照一模一樣」的預約，和快照裡那幾筆扣堂紀錄；有一筆對不上整支停。
--   5. fn_pr7rd_marker()：候選頁開啟時呼叫，回傳本輪識別碼。只有測試庫有這個函式，叫得到才代表實際連的是測試庫。
--   6. 全新測試庫才會放：12/29 占位課 13 筆、舊課沒台號 1 筆；場地表補 multi、group；會員自主訓練票改 5 堂、效期 2027-01-31。
--      每張票、每個場地改之前與改之後的整列都存進本輪紀錄，清理時用來核對有沒有被別人動過。
-- 這支可以重跑：本輪已存在時不重放資料，只補欄位、補占位快照、更新函式和觸發器；
-- 舊版自動收進可清理清單的非占位 ID 一律搬到待核對清單（沒有建立時快照，核准不收）。
do $t$
declare
  v_run constant text := 'pr7rd-r4-20261221';
  v_spec constant jsonb := '[
    {"id":"zzrd-1100-m1","start_time":"11:00","venue_unit":"multi_1","category":"私人教練","coach_id":"e_admin","member_id":null,"note":"真機點驗占位"},
    {"id":"zzrd-1100-m2","start_time":"11:00","venue_unit":"multi_2","category":"私人教練","coach_id":"e_admin","member_id":null,"note":"真機點驗占位"},
    {"id":"zzrd-1030-m3","start_time":"10:30","venue_unit":"multi_3","category":"私人教練","coach_id":"e_admin","member_id":null,"note":"真機點驗占位"},
    {"id":"zzrd-1400-m1","start_time":"14:00","venue_unit":"multi_1","category":"私人教練","coach_id":"e_admin","member_id":null,"note":"真機點驗占位"},
    {"id":"zzrd-1400-m2","start_time":"14:00","venue_unit":"multi_2","category":"私人教練","coach_id":"e_admin","member_id":null,"note":"真機點驗占位"},
    {"id":"zzrd-1330-m3","start_time":"13:30","venue_unit":"multi_3","category":"私人教練","coach_id":"e_admin","member_id":null,"note":"真機點驗占位"},
    {"id":"zzrd-1400-g1","start_time":"14:00","venue_unit":"group_1","category":"小班肌力","coach_id":"e_admin","member_id":null,"note":"真機點驗占位"},
    {"id":"zzrd-1400-t1","start_time":"14:00","venue_unit":"treadmill_1","category":"自主訓練","coach_id":"e_admin","member_id":null,"note":"真機點驗占位"},
    {"id":"zzrd-1400-t2","start_time":"14:00","venue_unit":"treadmill_2","category":"自主訓練","coach_id":"e_admin","member_id":null,"note":"真機點驗占位"},
    {"id":"zzrd-1630-m1","start_time":"16:30","venue_unit":"multi_1","category":"私人教練","coach_id":"e_admin","member_id":null,"note":"真機點驗占位"},
    {"id":"zzrd-1200-m1","start_time":"12:00","venue_unit":"multi_1","category":"私人教練","coach_id":"e_admin","member_id":null,"note":"真機點驗占位"},
    {"id":"zzrd-1200-m3","start_time":"12:00","venue_unit":"multi_3","category":"私人教練","coach_id":"e_admin","member_id":null,"note":"真機點驗占位"},
    {"id":"zzrd-1300-m2","start_time":"13:00","venue_unit":"multi_2","category":"私人教練","coach_id":"e_admin","member_id":null,"note":"真機點驗占位"},
    {"id":"zzrd-old-1800","start_time":"18:00","venue_unit":null,"category":"私人教練","coach_id":"e_coach","member_id":"m_reg","note":"舊課沒台號（真機點驗）"}]';
  v_date constant date := '2026-12-29';
  v_seed text[];
  v_uids uuid[];
  v_orig jsonb;
  v_vadd jsonb;
  s jsonb;
  b bookings;
  bad text[] := '{}';
begin
  if (select md5(system_identifier::text) from pg_control_system())<>'dd3f15b319b142c234259b5746560bc2' then raise exception 'TEST_ONLY'; end if;
  select array_agg(x->>'id' order by x->>'id') into v_seed from jsonb_array_elements(v_spec) x;

  if to_regclass('public._vwh_rd_run') is null then
    select array_agg(id order by email) into v_uids from auth.users where email in ('fd@staff.yugym.local','0900000001@member.yugym.local');
    if coalesce(array_length(v_uids,1),0)<>2 then raise exception '找不到兩個測試帳號'; end if;
    if exists (select 1 from bookings where date=v_date) then raise exception '2026-12-29 已有資料，停止'; end if;
    create table public._vwh_rd_run(run_id text primary key, started_at timestamptz not null, seed_ids text[] not null,
      tester_uids uuid[] not null, tickets jsonb not null, venues jsonb not null, closed_at timestamptz);
    create table public._vwh_rd_ids(run_id text not null references public._vwh_rd_run(run_id), booking_id text not null,
      how text not null, at timestamptz not null default now(), primary key(run_id, booking_id));
    create table public._vwh_rd_candidates(run_id text not null references public._vwh_rd_run(run_id), booking_id text not null,
      why text not null, at timestamptz not null default now(), primary key(run_id, booking_id));
    v_orig := jsonb_build_object('TK-19f7aa9231bf8ff',(select to_jsonb(t) from member_tickets t where id='TK-19f7aa9231bf8ff'),
                                 'TK-mrudybzs5af0',  (select to_jsonb(t) from member_tickets t where id='TK-mrudybzs5af0'));
    select coalesce(to_jsonb(array_agg(x)),'[]'::jsonb) into v_vadd from unnest(array['multi','group']) x where not exists (select 1 from venues where id=x);
    insert into venues(id,name,capacity,categories,active,sort_order) values
      ('multi','史密斯訓練架',3,'["私人教練","體驗"]'::jsonb,true,1),
      ('group','團課教室',1,'["小班肌力"]'::jsonb,true,3)
    on conflict (id) do nothing;
    update member_tickets set expire_date='2027-01-31', sessions_remaining=5 where id='TK-19f7aa9231bf8ff';
    insert into bookings(id,member_id,coach_id,category,date,start_time,duration,status,venue_unit,note,created_at)
      select x->>'id', x->>'member_id', x->>'coach_id', (x->>'category')::ticket_category, v_date, x->>'start_time', 60, 'booked', x->>'venue_unit', x->>'note', now()
        from jsonb_array_elements(v_spec) x where x->>'venue_unit' is not null;
    alter table bookings disable trigger trg_bookings_venue_whole_hour;
    insert into bookings(id,member_id,coach_id,category,date,start_time,duration,status,venue_unit,note,created_at)
      select x->>'id', x->>'member_id', x->>'coach_id', (x->>'category')::ticket_category, v_date, x->>'start_time', 60, 'booked', null, x->>'note', now()
        from jsonb_array_elements(v_spec) x where x->>'venue_unit' is null;
    alter table bookings enable trigger trg_bookings_venue_whole_hour;
    insert into public._vwh_rd_run(run_id, started_at, seed_ids, tester_uids, tickets, venues) values (v_run, now(), v_seed, v_uids,
      jsonb_build_object(
        'TK-19f7aa9231bf8ff', jsonb_build_object('before', v_orig->'TK-19f7aa9231bf8ff', 'after_setup', (select to_jsonb(t) from member_tickets t where id='TK-19f7aa9231bf8ff')),
        'TK-mrudybzs5af0',   jsonb_build_object('before', v_orig->'TK-mrudybzs5af0',   'after_setup', (select to_jsonb(t) from member_tickets t where id='TK-mrudybzs5af0'))),
      jsonb_build_object('added', v_vadd, 'after_setup', (select jsonb_object_agg(id, to_jsonb(v)) from venues v where id in ('multi','group'))));
    insert into public._vwh_rd_ids(run_id, booking_id, how) select v_run, x, 'seed' from unnest(v_seed) x;
  else
    raise notice '本輪 % 已存在，不重放資料，只補欄位、補占位快照、更新函式與觸發器', v_run;
  end if;
  revoke all on public._vwh_rd_run, public._vwh_rd_ids, public._vwh_rd_candidates from public, anon, authenticated;

  -- 補欄位：點驗日、可清理清單的快照、待核對清單的建立時快照與建立者
  alter table public._vwh_rd_run add column if not exists test_date date not null default '2026-12-29';
  alter table public._vwh_rd_ids add column if not exists snap jsonb;
  alter table public._vwh_rd_ids add column if not exists logs jsonb;
  alter table public._vwh_rd_candidates add column if not exists created_snap jsonb;
  alter table public._vwh_rd_candidates add column if not exists created_uid uuid;

  -- 舊版靠觸發器或備註自動收進可清理清單的 ID，一律搬到待核對清單（沒有建立時快照，核准不收）
  insert into public._vwh_rd_candidates(run_id, booking_id, why, at)
    select run_id, booking_id, '舊版自動記錄（不能核准）', at from public._vwh_rd_ids where run_id=v_run and how not in ('seed','approved') on conflict do nothing;
  delete from public._vwh_rd_ids where run_id=v_run and how not in ('seed','approved');

  -- 占位快照：先逐筆比對原日期、時段、台號、類別、教練、會員、備註、狀態、長度、沒有票、沒有扣堂紀錄，全部對才存
  if (select array_agg(x order by x) from unnest((select seed_ids from public._vwh_rd_run where run_id=v_run)) x) is distinct from v_seed then
    raise exception '本輪的占位 ID 和這支腳本不一樣，停止'; end if;
  for s in select x from jsonb_array_elements(v_spec) x
             where exists (select 1 from public._vwh_rd_ids i where i.run_id=v_run and i.booking_id=x->>'id' and i.how='seed' and i.snap is null) loop
    select * into b from bookings where id=s->>'id';
    if b.id is null then bad := bad || ((s->>'id')||' 不在');
    elsif b.date<>v_date or b.start_time<>s->>'start_time' or b.venue_unit is distinct from s->>'venue_unit'
       or b.category::text<>s->>'category' or b.coach_id is distinct from s->>'coach_id' or b.member_id is distinct from s->>'member_id'
       or b.note is distinct from s->>'note' or b.status::text<>'booked' or b.duration<>60 or b.ticket_id is not null then
      bad := bad || format('%s 和原本不同（現在 %s %s %s %s）', b.id, b.date, b.start_time, coalesce(b.venue_unit,'無台號'), b.status);
    elsif exists (select 1 from ticket_logs where booking_id=b.id) then bad := bad || (b.id||' 有扣堂紀錄');
    end if;
  end loop;
  if array_length(bad,1)>0 then raise exception '占位和原本放的不一樣，不存快照，停止：%', array_to_string(bad,'；'); end if;
  update public._vwh_rd_ids i set snap=(select to_jsonb(b2) from bookings b2 where b2.id=i.booking_id), logs='[]'::jsonb
   where i.run_id=v_run and i.how='seed' and i.snap is null;
  if exists (select 1 from public._vwh_rd_ids where run_id=v_run and (snap is null or logs is null)) then raise exception '還有沒快照的清單項目，停止'; end if;
end $t$;

-- 一筆預約的扣堂紀錄（整列，依 ID 排序），存快照和比對都用這個
create or replace function public.fn_pr7rd_logs(p_id text) returns jsonb language sql stable security definer set search_path to 'public','pg_catalog' as $f$
  select coalesce(jsonb_agg(to_jsonb(l) order by l.id), '[]'::jsonb) from ticket_logs l where l.booking_id=p_id
$f$;
revoke all on function public.fn_pr7rd_logs(text) from public, anon, authenticated;

-- 只記錄、不改值：點驗日或兩個測試帳號新增的預約，連同建立時快照和建立者，只進待核對清單。備註寫什麼都一樣。
create or replace function public.fn_pr7rd_capture() returns trigger language plpgsql security definer set search_path to 'public','pg_catalog' as $f$
declare r record;
begin
  select run_id, tester_uids, test_date into r from public._vwh_rd_run where closed_at is null order by started_at desc limit 1;
  if r.run_id is null then return null; end if;
  if new.date = r.test_date or auth.uid() = any(r.tester_uids) then
    insert into public._vwh_rd_candidates(run_id, booking_id, why, created_snap, created_uid)
    values (r.run_id, new.id, case when new.date = r.test_date then '點驗日新增' else '測試帳號新增' end, to_jsonb(new), auth.uid())
    on conflict do nothing;
  end if;
  return null;
end $f$;
revoke all on function public.fn_pr7rd_capture() from public, anon, authenticated;
drop trigger if exists trg_pr7rd_capture on public.bookings;
create trigger trg_pr7rd_capture after insert on public.bookings for each row execute function public.fn_pr7rd_capture();

-- 逐筆重查：可清理清單裡每個 ID，現在整列和扣堂紀錄都要和快照一模一樣；不一樣就回傳哪些欄位變了（清理會整支停下）
drop function if exists public.fn_pr7rd_recheck(text, text);
create function public.fn_pr7rd_recheck(p_run text, p_id text) returns text language plpgsql stable security definer set search_path to 'public','pg_catalog' as $f$
declare e public._vwh_rd_ids; cur jsonb; cols text;
begin
  select * into e from public._vwh_rd_ids where run_id=p_run and booking_id=p_id;
  if e.booking_id is null then return p_id||' 不在可清理清單'; end if;
  if e.snap is null or e.logs is null then return p_id||' 沒有快照'; end if;
  select to_jsonb(b) into cur from bookings b where b.id=p_id;
  if cur is null then return p_id||' 已經不在（被刪過）'; end if;
  if cur is distinct from e.snap then
    select string_agg(k, ',' order by k) into cols from (select jsonb_object_keys(cur) k union select jsonb_object_keys(e.snap)) x where (cur->k) is distinct from (e.snap->k);
    return format('%s 和快照不一樣（%s）', p_id, cols);
  end if;
  if public.fn_pr7rd_logs(p_id) is distinct from e.logs then return p_id||' 扣堂紀錄和快照不一樣'; end if;
  return null;
end $f$;
revoke all on function public.fn_pr7rd_recheck(text, text) from public, anon, authenticated;

-- 人工核准：只收待核對清單裡、由測試帳號在本輪新增、建立時快照還對得上的確切 ID。
-- 每個 ID 都要過：建立者是測試帳號、建立時間和會員和建立時一樣、本輪開始後才建立、會員只有一般會員、票和扣堂紀錄只用兩張測試票。
-- 有一個不過整批不收。過了才把「現在整列＋扣堂紀錄」存成快照放進可清理清單；之後再被改就清不掉。
drop function if exists public.fn_pr7rd_approve(text[]);
create or replace function public.fn_pr7rd_approve(p_ids text[], p_run text default 'pr7rd-r4-20261221') returns table(預約 text, 結果 text) language plpgsql security definer set search_path to 'public','pg_catalog' as $f$
declare r public._vwh_rd_run; c public._vwh_rd_candidates; b bookings; i text; tk constant text[] := array['TK-19f7aa9231bf8ff','TK-mrudybzs5af0']; bad text;
begin
  if (select md5(system_identifier::text) from pg_control_system())<>'dd3f15b319b142c234259b5746560bc2' then raise exception 'TEST_ONLY'; end if;
  select * into r from public._vwh_rd_run where run_id=p_run and closed_at is null;
  if r.run_id is null then raise exception '沒有未結束的本輪 %', p_run; end if;
  if coalesce(array_length(p_ids,1),0)=0 then raise exception '沒有填 ID'; end if;
  foreach i in array p_ids loop
    select * into c from public._vwh_rd_candidates where run_id=p_run and booking_id=i;
    if c.booking_id is null then raise exception '% 不在本輪待核對清單（不是點驗中新增的），整批不收', i; end if;
    if exists (select 1 from public._vwh_rd_ids where run_id=p_run and booking_id=i) then raise exception '% 已經在可清理清單，整批不收', i; end if;
    if c.created_snap is null or c.created_uid is null then raise exception '% 沒有建立時快照或建立者，整批不收', i; end if;
    if not (c.created_uid = any(r.tester_uids)) then raise exception '% 不是測試帳號建立的，整批不收', i; end if;
    select * into b from bookings where id=i for update;
    if b.id is null then raise exception '找不到預約 %，整批不收', i; end if;
    if b.created_at is distinct from (c.created_snap->>'created_at')::timestamptz or b.member_id is distinct from c.created_snap->>'member_id' then
      raise exception '% 的建立時間或會員和建立時快照不一樣，整批不收', i; end if;
    if b.created_at < r.started_at then raise exception '% 在本輪開始前就建立，整批不收', i; end if;
    if coalesce(b.member_id,'') <> 'm_reg' then raise exception '% 不是一般會員的預約，整批不收', i; end if;
    if exists (select 1 from jsonb_array_elements_text(case when jsonb_typeof(b.member_ids)='array' then b.member_ids else '[]'::jsonb end) m where m <> 'm_reg') then
      raise exception '% 有一般會員以外的同行會員，整批不收', i; end if;
    if (b.ticket_id is not null and not b.ticket_id = any(tk)) or (b.requested_ticket_id is not null and not b.requested_ticket_id = any(tk)) then
      raise exception '% 用了測試票以外的票，整批不收', i; end if;
    if b.seat_tickets is not null and exists (select 1 from jsonb_path_query(b.seat_tickets, 'strict $.** ? (@.type() == "string")') v
                                               where not ((v #>> '{}') = any(tk || array['m_reg']))) then
      raise exception '% 的座位票有測試票以外的值，整批不收', i; end if;
    select string_agg(distinct l.ticket_id, ',') into bad from ticket_logs l where l.booking_id=i and not l.ticket_id = any(tk);
    if bad is not null then raise exception '% 有測試票以外的扣堂紀錄 %，整批不收', i, bad; end if;
  end loop;
  foreach i in array p_ids loop
    insert into public._vwh_rd_ids(run_id, booking_id, how, snap, logs)
    values (p_run, i, 'approved', (select to_jsonb(b2) from bookings b2 where b2.id=i), public.fn_pr7rd_logs(i));
    預約 := i; 結果 := '已核准入清單（快照已存）'; return next;
  end loop;
end $f$;
revoke all on function public.fn_pr7rd_approve(text[], text) from public, anon, authenticated;

-- 候選頁用來確認實際連線：只有測試庫有，回傳本輪識別碼
create or replace function public.fn_pr7rd_marker() returns jsonb language sql stable security definer set search_path to 'public','pg_catalog' as $f$
  select jsonb_build_object('project','yugym-sprint3-test','run_id',(select run_id from public._vwh_rd_run where closed_at is null order by started_at desc limit 1))
$f$;
revoke all on function public.fn_pr7rd_marker() from public;
grant execute on function public.fn_pr7rd_marker() to anon, authenticated;

-- 清理用：p_apply=false 只列出會做什麼（preview_cleanup_test.sql），p_apply=true 才動手（cleanup_test.sql）。
-- 只刪可清理清單裡和快照一模一樣的預約，和快照裡記下的那幾筆扣堂紀錄（用扣堂紀錄 ID 刪，不用預約 ID 掃）。
-- 票券只在「現在的值＝準備後的值＋快照扣堂紀錄的增減、而且沒有別人的紀錄或其他欄位變動」時才放回準備前的值，否則整支停下。
-- 場地：準備時補的場地，在同一把鎖下核對整列和準備後快照一樣、沒有本輪以外的預約用到，才拿掉；被改過就整支停。
-- 「有沒有預約用到」先用預約系統的 fn_venue_unit_norm 把台號轉成統一寫法再比，舊寫法（大小寫、空白、連字號、補零、只寫場地類型）也算用到。
-- 其他欄位包含狀態和啟用時間：只要和準備後不一樣（例如被其他操作改成用完、退費、過期或啟用），就整支停下，不會覆蓋回舊值。
drop function if exists public.fn_pr7rd_cleanup(boolean);
create or replace function public.fn_pr7rd_cleanup(p_apply boolean, p_run text default 'pr7rd-r4-20261221') returns table(項目 text, 內容 text) language plpgsql security definer set search_path to 'public','pg_catalog' as $f$
declare
  r public._vwh_rd_run; ids text[]; lids text[]; k text; t jsonb; cur jsonb; aft jsonb; bef jsonb; d int; o int; cols text; vid text; n int;
  problems text[] := '{}'; vdel text[] := '{}';
begin
  if (select md5(system_identifier::text) from pg_control_system())<>'dd3f15b319b142c234259b5746560bc2' then raise exception 'TEST_ONLY'; end if;
  select * into r from public._vwh_rd_run where run_id=p_run and closed_at is null;
  if r.run_id is null then raise exception '找不到未結束的本輪 %', p_run; end if;
  -- 場地有沒有被用到，台號先用和預約系統相同的 fn_venue_unit_norm 轉成統一寫法再比（'Multi 2'、'MULTI-02'、' multi ' 都算 multi）
  if to_regprocedure('public.fn_venue_unit_norm(text)') is null then raise exception '找不到預約系統的台號轉換規則 fn_venue_unit_norm，停止'; end if;
  if p_apply then
    -- 鎖定：清理期間清單、扣堂紀錄、兩張票、預約表、場地表都不能再被別人新增或修改，所有核對和刪除都在這把鎖下做
    lock table public._vwh_rd_ids in share row exclusive mode;
    lock table public.ticket_logs in share row exclusive mode;
    lock table public.bookings in share row exclusive mode;
    lock table public.venues in share row exclusive mode;
    perform 1 from member_tickets where id in (select jsonb_object_keys(r.tickets)) for update;
    perform 1 from bookings where id in (select booking_id from public._vwh_rd_ids where run_id=p_run) for update;
  end if;
  select coalesce(array_agg(booking_id order by booking_id), '{}') into ids from public._vwh_rd_ids where run_id=p_run;
  select coalesce(array_agg(x->>'id' order by x->>'id'), '{}') into lids from public._vwh_rd_ids i, jsonb_array_elements(coalesce(i.logs,'[]'::jsonb)) x where i.run_id=p_run;
  for k in select e from (select public.fn_pr7rd_recheck(p_run, booking_id) e from public._vwh_rd_ids where run_id=p_run) x where e is not null loop
    problems := problems || k; 項目:='重查不過，停'; 內容:=k; return next; end loop;
  for k in select c.booking_id||' '||c.why||coalesce(' '||b.date||' '||b.start_time||' '||coalesce(b.member_id,'-'),'（已不在）') from public._vwh_rd_candidates c left join bookings b on b.id=c.booking_id
             where c.run_id=p_run and not exists (select 1 from public._vwh_rd_ids i where i.run_id=p_run and i.booking_id=c.booking_id) loop
    項目:='待核對（沒核准，不刪）'; 內容:=k; return next; end loop;
  for k in select b.id||' '||b.date||' '||b.start_time||' '||coalesce(b.venue_unit,'(場地未記錄)')||' '||b.status::text||' 來源:'||i.how
             from public._vwh_rd_ids i join bookings b on b.id=i.booking_id where i.run_id=p_run order by b.date,b.start_time,b.id loop
    項目:='刪預約'; 內容:=k; return next; end loop;
  for k in select l.id||' 票 '||l.ticket_id||' 預約 '||l.booking_id||' '||l.action::text||' '||l.delta from ticket_logs l where l.id = any(lids) order by l.created_at loop
    項目:='刪扣堂紀錄'; 內容:=k; return next; end loop;
  for k in select id||' '||start_time||' '||coalesce(venue_unit,'-') from bookings where date=r.test_date and not (id = any(ids)) loop
    項目:='不動（不在本輪清單）'; 內容:=k; return next; end loop;
  for k, t in select * from jsonb_each(r.tickets) loop
    select to_jsonb(m) into cur from member_tickets m where m.id=k; aft:=t->'after_setup'; bef:=t->'before';
    select coalesce(sum(delta),0) into d from ticket_logs where ticket_id=k and id = any(lids);
    select count(*) into o from ticket_logs where ticket_id=k and created_at >= r.started_at and not (id = any(lids));
    select string_agg(e.key, ',') into cols from jsonb_each(aft) e where e.key <> 'sessions_remaining' and (cur->e.key) is distinct from e.value;
    if cur is null or o>0 or cols is not null or (cur->>'sessions_remaining')::int <> (aft->>'sessions_remaining')::int + d then
      problems := problems || format('%s：現在 %s 堂，準備後 %s 堂、本輪增減 %s；別人的紀錄 %s 筆；其他欄位變動 %s', k, cur->>'sessions_remaining', aft->>'sessions_remaining', d, o, coalesce(cols,'無'));
      項目:='票券對不上，停'; 內容:=problems[array_length(problems,1)]; return next;
    else
      項目:='票券放回準備前'; 內容:=format('%s：%s 堂/%s → %s 堂/%s', k, cur->>'sessions_remaining', cur->>'expire_date', bef->>'sessions_remaining', bef->>'expire_date'); return next;
    end if;
  end loop;
  for vid in select jsonb_array_elements_text(r.venues->'added') loop
    if (select to_jsonb(v) from venues v where v.id=vid) is distinct from (r.venues->'after_setup'->vid) then
      problems := problems || format('場地 %s 在準備後被改過', vid); 項目:='場地對不上，停'; 內容:=vid; return next;
    elsif exists (select 1 from bookings b where not (b.id = any(ids)) and (public.fn_venue_unit_norm(b.venue_unit) = vid or public.fn_venue_unit_norm(b.venue_unit) like vid||'\_%')) then
      項目:='場地保留（還有本輪以外的預約用到）'; 內容:=vid; return next;
    else
      vdel := vdel || vid; 項目:='場地拿掉（本輪補的）'; 內容:=vid; return next;
    end if;
  end loop;
  if not p_apply then return; end if;
  if array_length(problems,1) > 0 then raise exception '停止清理，什麼都沒動：%', array_to_string(problems,'；'); end if;
  delete from ticket_logs where id = any(lids);
  get diagnostics n = row_count;
  if n <> coalesce(array_length(lids,1),0) then raise exception '扣堂紀錄刪除筆數 % 和快照 % 筆不符，停止', n, coalesce(array_length(lids,1),0); end if;
  delete from bookings where id = any(ids);
  get diagnostics n = row_count;
  if n <> coalesce(array_length(ids,1),0) then raise exception '預約刪除筆數 % 和清單 % 筆不符，停止', n, coalesce(array_length(ids,1),0); end if;
  for k, t in select * from jsonb_each(r.tickets) loop
    bef:=t->'before';
    update member_tickets set sessions_remaining=(bef->>'sessions_remaining')::int, expire_date=(bef->>'expire_date')::date,
      status=(bef->>'status')::ticket_status, activated_at=(bef->>'activated_at')::timestamptz where id=k;
  end loop;
  -- 場地：只刪上面判定要拿掉的，刪的當下再核對一次整列和準備後快照一樣、沒有任何預約用到，筆數不對就整支停
  foreach vid in array vdel loop
    delete from venues v where v.id = vid and to_jsonb(v) is not distinct from (r.venues->'after_setup'->vid)
      and not exists (select 1 from bookings b where public.fn_venue_unit_norm(b.venue_unit) = v.id or public.fn_venue_unit_norm(b.venue_unit) like v.id||'\_%');
    get diagnostics n = row_count;
    if n <> 1 then raise exception '場地 % 刪除前核對不符，停止', vid; end if;
  end loop;
  update public._vwh_rd_run set closed_at=now() where run_id=p_run;
  項目:='完成'; 內容:='本輪已結束'; return next;
end $f$;
revoke all on function public.fn_pr7rd_cleanup(boolean, text) from public, anon, authenticated;

select run_id, started_at, test_date, array_length(seed_ids,1) 占位筆數,
       (select count(*) from public._vwh_rd_ids i where i.run_id=r.run_id and i.snap is not null) 有快照筆數,
       (select count(*) from public._vwh_rd_candidates c where c.run_id=r.run_id) 待核對筆數
  from public._vwh_rd_run r;
