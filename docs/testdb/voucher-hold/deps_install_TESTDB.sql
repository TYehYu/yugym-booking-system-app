-- ═══ 測試庫相依結構「暫裝」（只裝測試庫缺的；已有的不碰）═══ 目標：測試庫 kucvxpjatptfckhlxptj（sysid 7662742571317219726）。尚未執行。
-- 為什麼：Codex 前置診斷（2026-11-29）確認測試庫缺：members.credit_balance、ticket_grant_requests.filled_by／filled_at、整張 member_credits。
--   折抵券 migration 的預檢要求它們存在（折抵儲值金、補單資訊）。**測試庫落後於正式結構，不是 migration 的錯**；不改 migration 的預檢去遷就。
-- ⚠ 形狀來源：這個 repo 沒有這幾個結構的正式 DDL（baseline 之後由前端／維運直接建立）；以下是依 index.html 的實際讀寫欄位推得的「最小形狀」，
--   **不保證與正式庫一模一樣**。正式庫是否已有、型別為何，須另行授權做唯讀核對（見 verify_deps_readonly.sql，同一份可離線產生對照）；本檔不是正式庫的 DDL 來源。
-- 另：invoices 也缺（Codex 驗收 2026-11-29：原交付檔先因缺 invoices 被預檢中止）。migration 只在預檢確認「invoices 存在」，不讀寫它的欄位；
--   **這裡建的是依前端 dbPut('invoices',row) 欄位推得的最小 stand-in（空表）——不是正式發票表，不能拿它當正式發票 schema 的相容證明**；正式 schema 比對尚未取得（須另行授權唯讀核對）。
-- 單一交易；目標守門（system_identifier 不符整支中止、零變更）；以 _vh_deps_manifest 逐項記錄「新增(added)」或「原有(preexisting)」，清理檔只動 added。
-- 新增表遵守專案規矩：建表 → 開 RLS → GRANT（authenticated／service_role；anon 不給）→ policy。
begin;
do $g$
begin
  if (select system_identifier::text from pg_control_system()) is distinct from '7662742571317219726' or current_database() <> 'postgres' then
    raise exception 'TARGET.GUARD 這支檔案只能在 測試庫 kucvxpjatptfckhlxptj 執行（叢集識別不符），已中止，沒有任何變更';
  end if;
  if to_regclass('public._vh_deps_manifest') is not null then
    raise exception 'DEPS 已安裝過（_vh_deps_manifest 已存在）；要重裝請先執行 deps_cleanup_TESTDB.sql';
  end if;
  if to_regclass('public.members') is null or to_regclass('public.ticket_grant_requests') is null or to_regprocedure('public.is_staff_desk()') is null then
    raise exception 'DEPS 前置缺 members／ticket_grant_requests／is_staff_desk()，中止';
  end if;
end $g$;

create table public._vh_deps_manifest (obj text primary key, action text not null check (action in ('added','preexisting')), at timestamptz not null default now());
revoke all on public._vh_deps_manifest from public, anon, authenticated, service_role;   -- 只有維運（postgres）看得到；API 看不到
alter table public._vh_deps_manifest enable row level security;

do $d$
declare r record;
begin
  -- 1) 欄位（只在缺少時新增；型別依前端用法：numeric／text／timestamptz）
  for r in select * from (values ('members','credit_balance','numeric default 0'),('ticket_grant_requests','filled_by','text'),('ticket_grant_requests','filled_at','timestamptz')) v(t,c,ddl) loop
    if exists (select 1 from information_schema.columns where table_schema='public' and table_name=r.t and column_name=r.c) then
      insert into public._vh_deps_manifest(obj, action) values ('column:'||r.t||'.'||r.c, 'preexisting');
    else
      execute format('alter table public.%I add column %I %s', r.t, r.c, r.ddl);
      insert into public._vh_deps_manifest(obj, action) values ('column:'||r.t||'.'||r.c, 'added');
    end if;
  end loop;
  -- 2) member_credits（前端 dbPut('member_credits',{id,member_id,delta,balance_after,source,ticket_id,note,operator,created_at})）
  -- 2b) invoices（stand-in：欄位取自前端開票流程寫入的列；只為了讓預檢的存在檢查成立；空表、RLS 開、僅 authenticated／service_role）
  if to_regclass('public.invoices') is not null then
    insert into public._vh_deps_manifest(obj, action) values ('table:invoices', 'preexisting');
  else
    create table public.invoices (
      id text primary key, merchant_order_no text, purchase_id text, member_id text, category text, buyer_name text, buyer_ubn text,
      buyer_email text, carrier_type text, carrier_num text, love_code text, print_flag text, amt numeric, tax_amt numeric, total_amt numeric,
      items jsonb, env text, created_by text, created_at timestamptz default now(), status text, raw_result jsonb);
    alter table public.invoices enable row level security;
    grant select, insert, update, delete on public.invoices to authenticated;
    grant select, insert, update, delete on public.invoices to service_role;
    create policy invoices_desk_all on public.invoices for all to authenticated using (is_staff_desk()) with check (is_staff_desk());
    insert into public._vh_deps_manifest(obj, action) values ('table:invoices', 'added');
  end if;
  if to_regclass('public.member_credits') is not null then
    insert into public._vh_deps_manifest(obj, action) values ('table:member_credits', 'preexisting');
  else
    create table public.member_credits (
      id text primary key, member_id text, delta numeric, balance_after numeric, source text,
      ticket_id text, note text, operator text, created_at timestamptz default now());
    alter table public.member_credits enable row level security;
    grant select, insert, update, delete on public.member_credits to authenticated;
    grant select, insert, update, delete on public.member_credits to service_role;
    create policy member_credits_desk_all on public.member_credits for all to authenticated using (is_staff_desk()) with check (is_staff_desk());
    insert into public._vh_deps_manifest(obj, action) values ('table:member_credits', 'added');
  end if;
end $d$;
commit;
