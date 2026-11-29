-- 折抵券預留＋原子結帳（2026-11-28；設計見 docs/handoff/voucher-hold-design/DESIGN_FOR_REVIEW.md v3.1）
-- ⚠ 尚未在任何資料庫執行；本檔只在本機撰寫與靜態檢查。測試庫驗收通過、你另行授權前不得套用。
-- 回復：20261128_voucher_hold_checkout_rollback.sql（保全式：不刪任何資料表與證據）。
--
-- 內容（一個交易）：
--  ① 預檢（缺少必要欄位就整個中止，不「拔欄位重寫」）
--  ② 切換開關 grant_flow_state（legacy／paused／enforce）——短暫暫停相關寫入後切換，新舊結帳不並行
--  ③ 新表 voucher_holds／grant_ops／grant_undos／grant_jobs（證據表不可改寫）
--  ④ 輔助：fn_grant_actor（在職＋角色）、fn_is_rpc_context（SECURITY INVOKER）、fn_voucher_free（統一預留計算）
--  ⑤ 恆等式約束觸發器（對所有角色，含既有 SECURITY DEFINER 函式）：每張折抵券 active 預留總量 ≤ 剩餘張數
--  ⑥ 守門觸發器（SECURITY INVOKER，只擋 authenticated／anon）G1–G5
--  ⑦ RPC：put／cancel／checkout／undo／set_sign／adjust／available／jobs／backfill／resolve／orphan／flow_set
--  ⑧ 三個非結帳建票入口：換票、App 訂單核發、舊系統匯入（由真實來源列推導票券內容，不收整份票券）
--
-- 鎖順序（全部函式一致，只准往下取）：
--   L0 操作鎖 pg_advisory_xact_lock('grant_op:'||op) → L1 contracts 該列 → L2 ticket_grant_requests 該列
--   → L3 members 該列 → L4 該會員折抵券 member_tickets（id 升序 FOR UPDATE）→（既有函式才會碰）bookings
--   與既有 fn_contract_adopt_holds（合約→申請→預約）的順序相容（子序列）。

begin;
-- ═══ 環境守門（PROD／套用前；由 gen_guarded.js 產生；失敗即關閉）═══
do $envguard$
declare v jsonb; x jsonb := '{"cluster":{"db":"postgres","sysid":"7637215626725903220","project_ref":null,"auth_instance":null},"objects":[{"acl":"{=X/supabase_auth_admin,supabase_auth_admin=X/supabase_auth_admin,dashboard_user=X/supabase_auth_admin}","sig":"auth.uid()","owner":"supabase_auth_admin","config":"","def_md5":"ea3b41bf29e2ad573067939329aa088e"},{"acl":"","sig":"current_employee_id()","owner":"postgres","config":"{\"search_path=public, pg_temp\"}","def_md5":"336c52943251704fc98e716a5e75b7d1"},{"acl":"","sig":"current_staff_role()","owner":"postgres","config":"{\"search_path=public, pg_temp\"}","def_md5":"feec55b751ae2d1f5e58823d91217d65"},{"acl":"{postgres=X/postgres}","sig":"fn_contracts_delete_cascade()","owner":"postgres","config":"{\"search_path=public, pg_temp\"}","def_md5":"d15bffa9b5acc1571cd913f90ec3d785"},{"acl":"{postgres=X/postgres,authenticated=X/postgres}","sig":"fn_grant_request_cancel(text,text)","owner":"postgres","config":"{\"search_path=public, pg_temp\"}","def_md5":"3e543e2e28154f31e97822619cd4099d"},{"acl":"{postgres=X/postgres}","sig":"fn_installment_collection_guard()","owner":"postgres","config":"{\"search_path=public, pg_temp\"}","def_md5":"22445d161632225ad719bcd3eca8e4ac"},{"acl":"{postgres=X/postgres}","sig":"fn_installment_signature_guard()","owner":"postgres","config":"{\"search_path=public, pg_temp\"}","def_md5":"d48cd5da5086a6c5b20d32f7ab46f934"},{"acl":"{postgres=X/postgres}","sig":"fn_log_change()","owner":"postgres","config":"{\"search_path=public, pg_temp\"}","def_md5":"ec1b3529d3206485a8ec65d86ff01c78"},{"acl":"{postgres=X/postgres}","sig":"fn_lottery_gate_log()","owner":"postgres","config":"","def_md5":"521ce6e266624ac33fc1d56f66b1fb9e"},{"acl":"{postgres=X/postgres}","sig":"fn_lottery_gate_pu()","owner":"postgres","config":"","def_md5":"597f2a3cf8e557ab71b7bd4d6cac8273"},{"acl":"{postgres=X/postgres}","sig":"fn_lottery_gate_tk()","owner":"postgres","config":"","def_md5":"3d3a7ea5270f7705d8520046125654d2"},{"acl":"{postgres=X/postgres}","sig":"fn_tgr_cancel_cascade()","owner":"postgres","config":"{\"search_path=public, pg_temp\"}","def_md5":"b315ef21cd1a71b4b0f63d234d30a43d"},{"acl":"{postgres=X/postgres}","sig":"fn_tk_today()","owner":"postgres","config":"{\"search_path=public, pg_temp\"}","def_md5":"0e56a027d482cff48c58b18f66adde21"},{"acl":"","sig":"is_admin()","owner":"postgres","config":"{\"search_path=public, pg_temp\"}","def_md5":"81e4d0aadea3c8699ff4e398b2b05528"},{"acl":"","sig":"is_any_staff()","owner":"postgres","config":"{\"search_path=public, pg_temp\"}","def_md5":"11ce596c050dfb6ac89b95e77da82596"},{"acl":"","sig":"is_staff_desk()","owner":"postgres","config":"{\"search_path=public, pg_temp\"}","def_md5":"46d2a4db99b29dd44bd667e91d32cbe3"},{"acl":"{postgres=X/postgres}","sig":"trg_tk_quota_guard()","owner":"postgres","config":"{\"search_path=public, pg_temp\"}","def_md5":"bab780b2faa21f17b2a01b4060b99b4f"},{"acl":"{postgres=X/postgres}","sig":"trg_tk_window_ledger()","owner":"postgres","config":"{\"search_path=public, pg_temp\"}","def_md5":"5ef50d5c5b4dd29607a192a6402b6ea4"}],"emp_hash":"9b4bc291c30157f46f770ed18a34eb1e","triggers":[{"n":"trg_change_log","t":"contracts","en":"O","def":"66726059f8e06bfd9904beea5fd3bc3c"},{"n":"trg_contracts_delete_cascade","t":"contracts","en":"O","def":"3755fbf4645fe2f157e067e6efbf4e4b"},{"n":"trg_installment_signature_guard","t":"contracts","en":"O","def":"7dcf2feb6ebe46c6d7f411d8969a7ac9"},{"n":"trg_change_log","t":"member_tickets","en":"O","def":"9bdf82b958d3fd2e8669929c9a2d8bf1"},{"n":"trg_installment_collection_guard","t":"member_tickets","en":"O","def":"4471a56c70ec5e6c4cab14c78bb8c3e0"},{"n":"trg_lottery_gate_tk","t":"member_tickets","en":"O","def":"f7f5c12107d3d9149d955a8034983d12"},{"n":"trg_tk_quota_guard","t":"member_tickets","en":"O","def":"8e51f22a936f6c7abfcb8f1a94f3b7d3"},{"n":"trg_change_log","t":"purchases","en":"O","def":"b58aaabd2b69b46409a01770ac99e6e2"},{"n":"trg_lottery_gate_pu","t":"purchases","en":"O","def":"487d3b113f82448e67b17e745b9cf2d6"},{"n":"trg_change_log","t":"ticket_grant_requests","en":"O","def":"93ea270411f460eb16f71ecf0d0ade00"},{"n":"trg_tgr_cancel_cascade","t":"ticket_grant_requests","en":"O","def":"09e532aad7ee82e3bc7a6fa649ad690d"},{"n":"trg_tgr_delete_cascade","t":"ticket_grant_requests","en":"O","def":"e44260ad6ab8b4f776a26d3e48112434"},{"n":"trg_change_log","t":"ticket_logs","en":"O","def":"e41ccaee2540c7698b06cb293acc6463"},{"n":"trg_lottery_gate_log","t":"ticket_logs","en":"O","def":"1e398112883d63427909d5a355f9e966"},{"n":"trg_tk_window_ledger","t":"ticket_logs","en":"O","def":"29d184fd5d9df19a914f4900a09649bc"}],"cols_hash":"ea9de52cad154d53d153b6dd39b23119","enums_hash":"57a44357ce5a10c0a8b3c4656f8a82c0","new_tables":[],"employee_status_values":{"active":14}}'::jsonb;
begin
  if x is null then
    raise exception 'GUARD(PROD) 尚未填入環境快照：請先唯讀執行 snapshot_readonly.sql，再用 gen_guarded.js 重新產生本檔（沒有任何變更）';
  end if;
  select jsonb_build_object(
  'cluster', jsonb_build_object(
    'db', current_database(),
    'sysid', case when exists (select 1 from pg_proc where proname = 'pg_control_system' and has_function_privilege(oid, 'execute'))
                  then (xpath('/table/row/system_identifier/text()', query_to_xml('select system_identifier from pg_control_system()', false, false, '')))[1]::text end,
    'project_ref', case when to_regclass('_realtime.tenants') is not null
                  then (xpath('/table/row/external_id/text()', query_to_xml('select external_id from _realtime.tenants order by external_id limit 1', false, false, '')))[1]::text end,
    'auth_instance', case when to_regclass('auth.instances') is not null
                  then (xpath('/table/row/id/text()', query_to_xml('select id from auth.instances order by id limit 1', false, false, '')))[1]::text end),
  'emp_hash',      (select md5(coalesce(string_agg(id, ',' order by id), '')) from public.employees),
  'cols_hash',     (select md5(coalesce(string_agg(c.relname||'.'||a.attname||':'||format_type(a.atttypid, a.atttypmod)||':'||a.attnotnull::text||':'||coalesce(pg_get_expr(d.adbin, d.adrelid), '')||':'||a.attgenerated::text||a.attidentity::text, ',' order by c.relname, a.attname), ''))
                      from pg_attribute a join pg_class c on c.oid = a.attrelid join pg_namespace n on n.oid = c.relnamespace
                      left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
                     where n.nspname = 'public' and c.relkind = 'r' and a.attnum > 0 and not a.attisdropped
                       and c.relname in ('member_tickets','ticket_grant_requests','purchases','contracts','ticket_logs','members','member_credits','bookings','ticket_types','course_plans','purchase_applications','employees','invoices')),
  'enums_hash',    (select md5(coalesce(string_agg(t.typname||':'||e.enumlabel, ',' order by t.typname, e.enumsortorder), ''))
                      from pg_enum e join pg_type t on t.oid = e.enumtypid join pg_namespace n on n.oid = t.typnamespace where n.nspname = 'public'),
  'triggers',      (select coalesce(jsonb_agg(jsonb_build_object('t', c.relname, 'n', g.tgname, 'def', md5(pg_get_triggerdef(g.oid)), 'en', g.tgenabled::text) order by c.relname, g.tgname), '[]'::jsonb)
                      from pg_trigger g join pg_class c on c.oid = g.tgrelid join pg_namespace n on n.oid = c.relnamespace
                     where not g.tgisinternal and n.nspname = 'public'
                       and c.relname in ('member_tickets','ticket_grant_requests','purchases','contracts','ticket_logs','voucher_holds','grant_ops','grant_undos','grant_invoice_inputs','grant_jobs','grant_flow_state')),
  'objects',       (select coalesce(jsonb_agg(jsonb_build_object('sig', p.oid::regprocedure::text, 'def_md5', md5(pg_get_functiondef(p.oid)),
                        'acl', coalesce(p.proacl::text, ''), 'owner', pg_get_userbyid(p.proowner), 'config', coalesce(p.proconfig::text, ''))
                        order by p.oid::regprocedure::text), '[]'::jsonb)
                      from pg_proc p where
                        (p.pronamespace = 'public'::regnamespace
                          and (p.proname like 'fn\_grant\_%' or p.proname like 'fn\_voucher\_%' or p.proname like 'fn\_guard\_%'
                               or p.proname in ('fn_is_rpc_context','fn_ticket_swap','fn_ticket_issue_from_app','fn_ticket_legacy_import',
                                                'fn_tk_today','is_staff_desk','is_any_staff','is_admin','current_staff_role','current_employee_id')))
                        or (p.pronamespace = 'auth'::regnamespace and p.proname = 'uid')
                        or p.oid in (select g.tgfoid from pg_trigger g join pg_class c on c.oid = g.tgrelid join pg_namespace n on n.oid = c.relnamespace
                                      where not g.tgisinternal and n.nspname = 'public'
                                        and c.relname in ('member_tickets','ticket_grant_requests','purchases','contracts','ticket_logs'))),
  'new_tables',    (select coalesce(jsonb_agg(jsonb_build_object('t', c.relname, 'owner', pg_get_userbyid(c.relowner), 'rls', c.relrowsecurity, 'force_rls', c.relforcerowsecurity,
                        'acl', coalesce(c.relacl::text, ''),
                        'cols', (select md5(string_agg(a.attname||':'||format_type(a.atttypid, a.atttypmod)||':'||a.attnotnull::text||':'||coalesce(pg_get_expr(d.adbin, d.adrelid), ''), ',' order by a.attname))
                                   from pg_attribute a left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum where a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped),
                        'policies', (select coalesce(jsonb_agg(jsonb_build_object('n', pl.policyname, 'perm', pl.permissive, 'roles', pl.roles::text, 'cmd', pl.cmd, 'q', pl.qual, 'w', pl.with_check) order by pl.policyname), '[]'::jsonb)
                                       from pg_policies pl where pl.schemaname = 'public' and pl.tablename = c.relname))
                        order by c.relname), '[]'::jsonb)
                      from pg_class c join pg_namespace n on n.oid = c.relnamespace
                     where n.nspname = 'public' and c.relkind = 'r'
                       and c.relname in ('voucher_holds','grant_ops','grant_undos','grant_invoice_inputs','grant_jobs','grant_flow_state')),
  'employee_status_values', (select coalesce(jsonb_object_agg(coalesce(status::text,'(null)'), n), '{}'::jsonb) from (select status, count(*) n from public.employees group by status) q)
) into v;
  if v->'cluster' is distinct from x->'cluster' then
    raise exception 'GUARD(PROD) 這個資料庫不是 PROD（叢集識別不符：預期 % ，實際 % ）— 已中止，沒有任何變更', x->'cluster', v->'cluster';
  end if;
  if v->>'emp_hash' <> x->>'emp_hash' then
    raise exception 'GUARD(PROD) 這個資料庫不是 PROD（員工名單指紋不符）— 已中止，沒有任何變更';
  end if;
  if v->>'cols_hash' <> x->>'cols_hash' then
    raise exception 'GUARD(PROD) 相關資料表欄位（型別／預設值／NOT NULL）與快照不同 — 已中止';
  end if;
  if v->>'enums_hash' <> x->>'enums_hash' then
    raise exception 'GUARD(PROD) enum 型別內容與快照不同 — 已中止';
  end if;
  if v->'triggers' is distinct from x->'triggers' then
    raise exception 'GUARD(PROD) 相關資料表的觸發器（含完整定義與啟用狀態）與快照不同：% — 已中止', (select string_agg(distinct coalesce(e->>'sig', (e->>'t')||coalesce('.'||(e->>'n'),'')), ', ') from (
    select e from jsonb_array_elements(v->'triggers') e where not (x->'triggers') @> jsonb_build_array(e)
    union all select e from jsonb_array_elements(x->'triggers') e where not (v->'triggers') @> jsonb_build_array(e)) d);
  end if;
  if v->'objects' is distinct from x->'objects' then
    raise exception 'GUARD(PROD) 既有函式（簽章／定義本體／ACL／擁有者／search_path）與快照不同：% — 不可取代或刪除與預期不符的物件，已中止', (select string_agg(distinct coalesce(e->>'sig', (e->>'t')||coalesce('.'||(e->>'n'),'')), ', ') from (
    select e from jsonb_array_elements(v->'objects') e where not (x->'objects') @> jsonb_build_array(e)
    union all select e from jsonb_array_elements(x->'objects') e where not (v->'objects') @> jsonb_build_array(e)) d);
  end if;
  if v->'new_tables' is distinct from x->'new_tables' then
    raise exception 'GUARD(PROD) 新表的 RLS／政策／權限／欄位與快照不同：% — 已中止', (select string_agg(distinct coalesce(e->>'sig', (e->>'t')||coalesce('.'||(e->>'n'),'')), ', ') from (
    select e from jsonb_array_elements(v->'new_tables') e where not (x->'new_tables') @> jsonb_build_array(e)
    union all select e from jsonb_array_elements(x->'new_tables') e where not (v->'new_tables') @> jsonb_build_array(e)) d);
  end if;
end $envguard$;
set local lock_timeout = '10s';

-- ① 預檢 ---------------------------------------------------------------------------------------
do $pre$
declare r record;
begin
  for r in
    select * from (values
      ('member_tickets','id'),('member_tickets','member_id'),('member_tickets','ticket_type_id'),
      ('member_tickets','sessions_remaining'),('member_tickets','status'),('member_tickets','source'),
      ('member_tickets','expire_date'),('member_tickets','sessions_total'),
      ('members','id'),('members','credit_balance'),
      ('ticket_logs','id'),('ticket_logs','ticket_id'),('ticket_logs','action'),('ticket_logs','delta'),
      ('ticket_logs','operator'),('ticket_logs','note'),
      ('purchases','id'),('purchases','ticket_id'),
      ('member_credits','id'),('member_credits','member_id'),('member_credits','delta'),
      ('member_credits','balance_after'),('member_credits','source'),
      ('contracts','id'),('contracts','ticket_id'),('contracts','signed_at'),('contracts','amount'),
      ('contracts','note'),('contracts','expire_date'),
      ('ticket_grant_requests','id'),('ticket_grant_requests','member_id'),('ticket_grant_requests','status'),
      ('ticket_grant_requests','payload'),('ticket_grant_requests','contract_id'),
      ('ticket_grant_requests','ticket_id'),('ticket_grant_requests','amount'),
      ('ticket_grant_requests','issued_at'),('ticket_grant_requests','reviewed_by'),
      ('ticket_grant_requests','reviewed_at'),('ticket_grant_requests','filled_by'),
      ('ticket_grant_requests','filled_at'),('ticket_grant_requests','cancel_reason'),
      ('ticket_grant_requests','sign_type'),('ticket_grant_requests','note'),
      ('ticket_types','id'),('ticket_types','category'),
      ('employees','id'),('employees','auth_id'),('employees','role'),('bookings','id'),('bookings','ticket_id'),('bookings','status'),
      ('bookings','contract_id'),('bookings','pending_contract'),('bookings','member_id'),   -- 既有取消入口（原版本體）使用
      ('purchase_applications','id'),('purchase_applications','status'),('purchase_applications','invoice_status'),
      ('purchase_applications','invoice_number'),('purchase_applications','invoice_type'),
      ('purchase_applications','reviewed_at'),('purchase_applications','reviewed_by')
    ) as v(t,c)
  loop
    if not exists (select 1 from information_schema.columns
                    where table_schema='public' and table_name=r.t and column_name=r.c) then
      raise exception 'PRECHECK 缺少欄位 public.%.%，整個 migration 中止（沒有任何變更）', r.t, r.c;
    end if;
  end loop;
  if to_regclass('public.course_plans') is null or to_regclass('public.purchase_applications') is null
     or to_regclass('public.invoices') is null then
    raise exception 'PRECHECK 缺少 course_plans／purchase_applications／invoices，整個 migration 中止';
  end if;
  if to_regprocedure('public.fn_tk_today()') is null then
    raise exception 'PRECHECK 缺少 fn_tk_today()，整個 migration 中止';
  end if;
  if to_regprocedure('public.current_employee_id()') is null or to_regprocedure('public.is_staff_desk()') is null then
    raise exception 'PRECHECK 缺少 current_employee_id()／is_staff_desk()，整個 migration 中止';
  end if;
  -- 既有二參數取消入口：只接受「已知原版」（md5 釘死）；不同就中止，不取代、不刪除
  if to_regprocedure('public.fn_grant_request_cancel(text,text)') is not null and to_regclass('public.grant_flow_state') is null   -- 尚未套用過才檢查（重套由下方「已存在」守門處理）
     and md5(pg_get_functiondef(to_regprocedure('public.fn_grant_request_cancel(text,text)'))) <> '3e543e2e28154f31e97822619cd4099d' then
    raise exception 'PRECHECK 既有 fn_grant_request_cancel(text,text) 與已知原版不同（md5=%），整個 migration 中止（沒有任何變更）',
      md5(pg_get_functiondef(to_regprocedure('public.fn_grant_request_cancel(text,text)')));
  end if;
end $pre$;

-- 重複套用守門：新物件（資料表與函式）已存在就中止，避免靜默取代同名物件；確定要重套請先 set local yugym.vh_reapply = '1'
do $exists$
declare v_hit text;
begin
  if coalesce(current_setting('yugym.vh_reapply', true),'') = '1' then return; end if;
  select string_agg(x, '、') into v_hit from (
    select 'table:'||c.relname x from pg_class c where c.relnamespace = 'public'::regnamespace
       and c.relname in ('voucher_holds','grant_ops','grant_undos','grant_jobs','grant_flow_state','grant_invoice_inputs')
    union all
    select 'function:'||p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace
       and p.oid is distinct from to_regprocedure('public.fn_grant_request_cancel(text,text)')   -- 已知原版（已在預檢驗過 md5），由下方「銜接」處理
       and (p.proname like 'fn_grant_%' or p.proname like 'fn_voucher_%' or p.proname like 'fn_guard_%'
            or p.proname in ('fn_is_rpc_context','fn_ticket_swap','fn_ticket_issue_from_app','fn_ticket_legacy_import'))) q;
  if v_hit is not null then
    raise exception 'MIGRATION 中止：已存在 %（可能已套用過或有同名物件；沒有任何變更）', v_hit;
  end if;
end $exists$;

-- ② 切換開關 -----------------------------------------------------------------------------------
create table if not exists public.grant_flow_state (
  id integer primary key check (id = 1),
  mode text not null default 'legacy' check (mode in ('legacy','paused','enforce')),
  invoice_auto_retry boolean not null default false,   -- 外部去重未驗證前保持 false（§4c）
  changed_at timestamptz not null default now(),
  changed_by text,
  cancel2_orig_md5 text                                -- 套用前既有二參數取消入口的 md5（沒有就是 null）；回復檔據此逐字還原
);
insert into public.grant_flow_state(id) values (1) on conflict (id) do nothing;
update public.grant_flow_state set cancel2_orig_md5 = md5(pg_get_functiondef(to_regprocedure('public.fn_grant_request_cancel(text,text)')))
 where id = 1 and cancel2_orig_md5 is null and to_regprocedure('public.fn_grant_request_cancel(text,text)') is not null
   and md5(pg_get_functiondef(to_regprocedure('public.fn_grant_request_cancel(text,text)'))) = '3e543e2e28154f31e97822619cd4099d';   -- 只記錄已知原版（重套時不會把包裝誤記成原版）
alter table public.grant_flow_state enable row level security;
revoke all on public.grant_flow_state from public, anon, authenticated, service_role;
grant select on public.grant_flow_state to authenticated;
grant select, insert, update, delete on public.grant_flow_state to service_role;
drop policy if exists grant_flow_state_read on public.grant_flow_state;
create policy grant_flow_state_read on public.grant_flow_state for select to authenticated using (is_any_staff());

-- ③ 新表 ---------------------------------------------------------------------------------------
create table if not exists public.voucher_holds (
  request_id text not null,
  ticket_id text not null,
  gen integer not null default 1,   -- 世代：同一單同一張券被替換後再選中，是新的一列（舊列保留為 released 證據，不復活）
  qty integer not null check (qty > 0),
  status text not null default 'active' check (status in ('active','consumed','released')),
  ref_op text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (request_id, ticket_id, gen)
);
create unique index if not exists uq_vh_active on public.voucher_holds(request_id, ticket_id) where status = 'active';
create index if not exists idx_vh_ticket_active on public.voucher_holds(ticket_id) where status = 'active';

create table if not exists public.grant_ops (
  op_id text primary key,
  request_id text unique,
  member_id text not null,
  actor text not null,
  payload_hash text not null,
  ticket_id text not null,
  purchase_id text,
  result jsonb not null,
  created_at timestamptz not null default now()
);

create table if not exists public.grant_undos (
  undo_op text primary key,
  op_id text not null unique references public.grant_ops(op_id),
  actor text not null,
  result jsonb not null,
  created_at timestamptz not null default now()
);

create table if not exists public.grant_invoice_inputs (   -- 結帳當下的發票輸入（不可變）；發票工作與偏好寫回都只讀這裡，不信重送時的內容
  op_id text primary key references public.grant_ops(op_id),
  inv jsonb not null,
  created_at timestamptz not null default now()
);

create table if not exists public.grant_jobs (
  op_id text not null,
  kind text not null check (kind in ('invoice','invoice_void','notify')),
  state text not null default 'pending' check (state in ('pending','claimed','done','failed','unknown','cancelled')),
  claim_token text,
  lease_until timestamptz,
  attempts integer not null default 0,
  definitive_failure boolean not null default false,
  result jsonb,
  updated_at timestamptz not null default now(),
  primary key (op_id, kind)
);

alter table public.voucher_holds enable row level security;
revoke all on public.voucher_holds from public, anon, authenticated, service_role;
grant select on public.voucher_holds to authenticated;                        -- 員工唯讀（policy：is_staff_desk）；沒有任何寫入權限
grant select, insert, update, delete on public.voucher_holds to service_role; -- 新表守則：service_role 一張都不能漏
drop policy if exists voucher_holds_staff_read on public.voucher_holds;
create policy voucher_holds_staff_read on public.voucher_holds for select to authenticated using (is_staff_desk());
alter table public.grant_ops enable row level security;
revoke all on public.grant_ops from public, anon, authenticated, service_role;
grant select on public.grant_ops to authenticated;                        -- 員工唯讀（policy：is_staff_desk）；沒有任何寫入權限
grant select, insert, update, delete on public.grant_ops to service_role; -- 新表守則：service_role 一張都不能漏
drop policy if exists grant_ops_staff_read on public.grant_ops;
create policy grant_ops_staff_read on public.grant_ops for select to authenticated using (is_staff_desk());
alter table public.grant_undos enable row level security;
revoke all on public.grant_undos from public, anon, authenticated, service_role;
grant select on public.grant_undos to authenticated;                        -- 員工唯讀（policy：is_staff_desk）；沒有任何寫入權限
grant select, insert, update, delete on public.grant_undos to service_role; -- 新表守則：service_role 一張都不能漏
drop policy if exists grant_undos_staff_read on public.grant_undos;
create policy grant_undos_staff_read on public.grant_undos for select to authenticated using (is_staff_desk());
alter table public.grant_invoice_inputs enable row level security;
revoke all on public.grant_invoice_inputs from public, anon, authenticated, service_role;
grant select on public.grant_invoice_inputs to authenticated;                        -- 員工唯讀；沒有任何寫入權限
grant select, insert, update, delete on public.grant_invoice_inputs to service_role; -- 新表守則：service_role 一張都不能漏
drop policy if exists grant_invoice_inputs_staff_read on public.grant_invoice_inputs;
create policy grant_invoice_inputs_staff_read on public.grant_invoice_inputs for select to authenticated using (is_staff_desk());
alter table public.grant_jobs enable row level security;
revoke all on public.grant_jobs from public, anon, authenticated, service_role;
grant select on public.grant_jobs to authenticated;                        -- 員工唯讀（policy：is_staff_desk）；沒有任何寫入權限
grant select, insert, update, delete on public.grant_jobs to service_role; -- 新表守則：service_role 一張都不能漏
drop policy if exists grant_jobs_staff_read on public.grant_jobs;
create policy grant_jobs_staff_read on public.grant_jobs for select to authenticated using (is_staff_desk());
-- authenticated 只有 select（員工），沒有任何寫入權限；寫入只經下列 SECURITY DEFINER 函式。
-- 新增欄位（flow_ver／hold_state）放在既有單據表：只能由函式寫（G1 保護）。
alter table public.ticket_grant_requests add column if not exists flow_ver integer;
alter table public.ticket_grant_requests add column if not exists hold_state text;
alter table public.ticket_grant_requests add column if not exists signed_snapshot jsonb;   -- 送簽當下鎖定的簽署條件（見 fn_grant_signed_fields）

-- 證據不可改寫：grant_ops／grant_undos 一律不可 UPDATE／DELETE／TRUNCATE（連 SECURITY DEFINER 函式也不行）
create or replace function public.fn_grant_evidence_guard() returns trigger
language plpgsql security invoker set search_path to 'public','pg_temp' as $g$
begin
  raise exception 'GRANT.EVIDENCE_IMMUTABLE 結帳與退回紀錄是證據，不可修改、刪除或清空';
end $g$;
drop trigger if exists trg_grant_ops_immutable on public.grant_ops;
create trigger trg_grant_ops_immutable before update or delete on public.grant_ops
  for each row execute function public.fn_grant_evidence_guard();
drop trigger if exists trg_grant_ops_notruncate on public.grant_ops;
create trigger trg_grant_ops_notruncate before truncate on public.grant_ops
  for each statement execute function public.fn_grant_evidence_guard();
drop trigger if exists trg_grant_inv_immutable on public.grant_invoice_inputs;
create trigger trg_grant_inv_immutable before update or delete on public.grant_invoice_inputs
  for each row execute function public.fn_grant_evidence_guard();
drop trigger if exists trg_grant_inv_notruncate on public.grant_invoice_inputs;
create trigger trg_grant_inv_notruncate before truncate on public.grant_invoice_inputs
  for each statement execute function public.fn_grant_evidence_guard();
drop trigger if exists trg_grant_undos_immutable on public.grant_undos;
create trigger trg_grant_undos_immutable before update or delete on public.grant_undos
  for each row execute function public.fn_grant_evidence_guard();
drop trigger if exists trg_grant_undos_notruncate on public.grant_undos;
create trigger trg_grant_undos_notruncate before truncate on public.grant_undos
  for each statement execute function public.fn_grant_evidence_guard();

-- voucher_holds：不可刪除、不可倒退狀態（active→consumed／released 單向）、不可改 ticket／request／qty 以外的證據欄
create or replace function public.fn_voucher_holds_guard() returns trigger
language plpgsql security invoker set search_path to 'public','pg_temp' as $g$
begin
  if tg_op = 'DELETE' or tg_op = 'TRUNCATE' then
    raise exception 'GRANT.EVIDENCE_IMMUTABLE 預留紀錄不可刪除（只能釋放或消耗）';
  end if;
  if new.request_id <> old.request_id or new.ticket_id <> old.ticket_id or new.gen <> old.gen then
    raise exception 'GRANT.EVIDENCE_IMMUTABLE 預留紀錄的單號、券與世代不可變更';
  end if;
  if old.status <> 'active' and (new.status <> old.status or new.qty <> old.qty) then
    raise exception 'GRANT.EVIDENCE_IMMUTABLE 已消耗或已釋放的預留不可再變更';
  end if;
  return new;
end $g$;
drop trigger if exists trg_voucher_holds_guard on public.voucher_holds;
create trigger trg_voucher_holds_guard before update or delete on public.voucher_holds
  for each row execute function public.fn_voucher_holds_guard();
drop trigger if exists trg_voucher_holds_notruncate on public.voucher_holds;
create trigger trg_voucher_holds_notruncate before truncate on public.voucher_holds
  for each statement execute function public.fn_voucher_holds_guard();

-- 帳本證據：note 帶「｜gop:」的 ticket_logs 不可改、不可刪（含 SECURITY DEFINER；退回只追加 refund 帳）
create or replace function public.fn_grant_log_guard() returns trigger
language plpgsql security invoker set search_path to 'public','pg_temp' as $g$
begin
  if coalesce(old.note,'') like '%｜gop:%' then
    raise exception 'GRANT.EVIDENCE_IMMUTABLE 新結帳的帳本是證據，不可修改或刪除（退回請走精確退回）';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $g$;
drop trigger if exists trg_grant_log_guard on public.ticket_logs;
create trigger trg_grant_log_guard before update or delete on public.ticket_logs
  for each row execute function public.fn_grant_log_guard();

-- ④ 輔助函式 -----------------------------------------------------------------------------------
-- 角色判斷：SECURITY INVOKER（明確）。瀏覽器請求以 authenticated／anon 執行；SECURITY DEFINER 函式內為擁有者。
create or replace function public.fn_is_rpc_context() returns boolean
language sql stable security invoker set search_path to 'public','pg_temp'
as $f$ select current_user not in ('authenticated','anon') $f$;

-- 目前模式（讀取，任何人）
create or replace function public.fn_grant_mode() returns text
language sql stable security definer set search_path to 'public','pg_temp'
as $f$ select coalesce((select mode from public.grant_flow_state where id = 1), 'legacy') $f$;

-- 操作人：在職（employees 有對應 auth、status 非 inactive、無已到期的 resign_date）＋角色。
-- p_admin_only＝true 時只收 admin。回傳員工 id；不合格丟例外（不洩漏任何資料）。
create or replace function public.fn_grant_actor(p_admin_only boolean default false) returns text
language plpgsql stable security definer set search_path to 'public','pg_temp' as $f$
declare e record; j jsonb;
begin
  select * into e from employees where auth_id = auth.uid() limit 1;
  if not found then raise exception 'GRANT.NOT_STAFF 找不到你的員工身分'; end if;
  j := to_jsonb(e);
  if coalesce(j->>'status','active') <> 'active'      -- 在職白名單：只有 active（inactive／resigned／unpaid_leave 等一律不可）
     or (nullif(j->>'resign_date','') is not null and (j->>'resign_date')::date <= public.fn_tk_today()) then
    raise exception 'GRANT.NOT_ACTIVE 此帳號已離職或停用，不能執行這項操作';
  end if;
  if p_admin_only then
    if j->>'role' <> 'admin' then raise exception 'GRANT.NOT_ADMIN 只有管理員可以執行這項操作'; end if;
  elsif j->>'role' not in ('admin','front_desk') then
    raise exception 'GRANT.NOT_DESK 只有管理員或櫃台可以執行這項操作';
  end if;
  return e.id;
end $f$;

-- 流程閘門：legacy＝新函式拒用；paused＝新函式與受保護寫入一律暫停；enforce＝新流程啟用
create or replace function public.fn_grant_gate(p_need_new boolean default true) returns void
language plpgsql stable security definer set search_path to 'public','pg_temp' as $f$
declare m text := public.fn_grant_mode();
begin
  if m = 'paused' then
    raise exception 'GRANT.PAUSED 結帳系統正在升級切換，請稍候幾分鐘再試（這次沒有任何變更）';
  elsif m = 'legacy' and p_need_new then
    raise exception 'GRANT.FLOW_NOT_ACTIVE 新結帳流程尚未啟用（這次沒有任何變更）';
  end if;
end $f$;

-- 統一預留計算（唯一實作）：回傳 {eligible, held_other, free}
--   eligible   ＝該會員該券種「usable、sessions_remaining>0、未過期」的張數合計
--   held_other ＝所有 active 預留合計，**排除 p_exclude_request 一次**（本單替換時只排除自身預留一次；無單則不排除）
--   free       ＝ eligible − held_other；預留只計在合格券上（過期／用完／退回的券上的預留不算占用，但也不算有效供給）
create or replace function public.fn_voucher_free(p_member text, p_type text, p_exclude_request text default null) returns jsonb
language plpgsql stable security definer set search_path to 'public','pg_temp' as $f$
declare v_el integer; v_ho integer;
begin
  select coalesce(sum(t.sessions_remaining),0) into v_el
    from member_tickets t
   where t.member_id = p_member and t.ticket_type_id = p_type
     and t.status::text = 'usable' and t.sessions_remaining > 0
     and (t.expire_date is null or t.expire_date >= public.fn_tk_today());
  select coalesce(sum(h.qty),0) into v_ho
    from voucher_holds h join member_tickets t on t.id = h.ticket_id
   where h.status = 'active'
     and t.member_id = p_member and t.ticket_type_id = p_type
     and t.status::text = 'usable' and t.sessions_remaining > 0
     and (t.expire_date is null or t.expire_date >= public.fn_tk_today())
     and (p_exclude_request is null or h.request_id <> p_exclude_request);
  return jsonb_build_object('eligible', v_el, 'held_other', v_ho, 'free', v_el - v_ho);
end $f$;

-- ⑤ 恆等式：每張券 active 預留合計 ≤ 剩餘張數（對所有角色生效，含既有 SECURITY DEFINER 函式；延後到交易結束檢查）
create or replace function public.fn_voucher_invariant() returns trigger
language plpgsql security definer set search_path to 'public','pg_temp' as $g$   -- 要看得到所有預留（不受呼叫者 RLS 影響），故為 DEFINER；它只做檢查，不改資料
declare v_tid text; v_sum integer; v_rem integer; v_st text;
begin
  if tg_table_name = 'voucher_holds' then v_tid := new.ticket_id; else v_tid := new.id; end if;   -- 不能寫成單一 case：plpgsql 會對不存在的 record 欄位在執行時報錯
  select coalesce(sum(qty),0) into v_sum from public.voucher_holds where ticket_id = v_tid and status = 'active';
  if v_sum = 0 then return null; end if;
  select sessions_remaining, status::text into v_rem, v_st from public.member_tickets where id = v_tid;
  if v_rem is null or v_rem < v_sum then
    raise exception 'VOUCHER.HELD 這張折抵券有 % 張已被待結帳合約預留，剩餘只有 % 張，不能這樣調整（先取消或結帳該合約）', v_sum, coalesce(v_rem,0);
  end if;
  return null;
end $g$;
drop trigger if exists trg_vh_invariant_h on public.voucher_holds;
create constraint trigger trg_vh_invariant_h after insert or update on public.voucher_holds
  deferrable initially deferred for each row execute function public.fn_voucher_invariant();
drop trigger if exists trg_vh_invariant_t on public.member_tickets;
create constraint trigger trg_vh_invariant_t after update of sessions_remaining, status on public.member_tickets
  deferrable initially deferred for each row when (new.ticket_type_id like 'tt-discount-%') execute function public.fn_voucher_invariant();

-- ⑤b 有有效預留的券不可被刪除、也不可換類型／換會員（對所有角色生效，含 SECURITY DEFINER 路徑）。
--   共存驗證（本機）發現：抽獎更正 fn_lottery_fix 對券是「刪舊票→以同一個 id 發新票」，可把被預留的 $300 教練課折抵券換成按摩折抵券，
--   預留卻仍掛在同一個券 id 上、通過恆等式（只看張數）。這裡在 BEFORE DELETE／換類型時直接擋下，整筆回滾。
create or replace function public.fn_voucher_no_change_held() returns trigger
language plpgsql security definer set search_path to 'public','pg_temp' as $g$
begin
  if tg_op = 'UPDATE' and old.ticket_type_id is not distinct from new.ticket_type_id and old.member_id is not distinct from new.member_id then return new; end if;
  if exists (select 1 from public.voucher_holds where ticket_id = old.id and status = 'active') then
    raise exception 'VOUCHER.HELD 這張券已被待結帳合約預留，不能刪除或更換類型／會員（先取消或結帳該合約）';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $g$;
drop trigger if exists trg_vh_no_change_held on public.member_tickets;
create trigger trg_vh_no_change_held before delete or update of ticket_type_id, member_id on public.member_tickets
  for each row execute function public.fn_voucher_no_change_held();

-- 簽署條件：送簽那一刻鎖定的欄位；put／結帳都用同一支比對
create or replace function public.fn_grant_signed_fields(p jsonb) returns jsonb
language sql immutable security invoker set search_path to 'public','pg_temp' as $f$
  select jsonb_build_object('tt', p->'plan'->>'ticket_type_id', 'plan_name', p->'plan'->>'name', 'total', p->'total',
    'dealAmount', p->'dealAmount', 'paidAmount', p->'paidAmount', 'voucherN', p->'voucherN', 'voucherAmt', p->'voucherAmt',
    'isInstall', coalesce(p->'isInstall','false'::jsonb), 'installCount', p->'installCount', 'firstAmount', p->'firstAmount',
    'unlocked', p->'unlocked', 'installment', p->'installment')
$f$;

-- 折抵券券種對照（與前端 VOUCHER_TT 同義）
create or replace function public.fn_voucher_type_of(p_tt text) returns text
language sql stable security definer set search_path to 'public','pg_temp' as $f$
  select case (select category::text from ticket_types where id = p_tt)
           when '私人教練' then 'tt-discount-pt300' when '運動按摩' then 'tt-discount-ms300' end
$f$;

-- 結帳內容的後端驗證（put 與結帳共用唯一實作）：數字不變式、分期結構、折抵券規則（每 4 堂 1 張、金額吸收得了）。
-- 不信前端：前端的同名檢查只是提示。
create or replace function public.fn_grant_check_payload(p jsonb) returns void
language plpgsql stable security definer set search_path to 'public','pg_temp' as $f$
declare v_total integer; v_vn integer; v_vamt numeric; v_deal numeric; v_paid numeric; v_inst boolean; v_n integer;
        v_first numeric; v_vt text; v_base_sessions integer; v_base_amt numeric; v_i integer; v_seg integer := 0; v_amt numeric := 0;
begin
  v_total := coalesce(nullif(p->>'total','')::int, 0);
  if v_total < 1 or v_total > 1000 then raise exception 'GRANT.BAD_ARGS 堂數不正確'; end if;
  v_vn := coalesce(nullif(p->>'voucherN','')::int, 0);
  v_vamt := coalesce(nullif(p->>'voucherAmt','')::numeric, 0);
  v_deal := coalesce(nullif(p->>'dealAmount','')::numeric, 0);
  v_paid := coalesce(nullif(p->>'paidAmount','')::numeric, 0);
  v_inst := coalesce((p->>'isInstall')::boolean, false);
  v_first := coalesce(nullif(p->>'firstAmount','')::numeric, 0);
  if v_deal < 0 or v_deal > 1000000 or v_vn < 0 then raise exception 'GRANT.BAD_ARGS 金額或張數不正確'; end if;
  if v_vamt <> v_vn * 300 then raise exception 'GRANT.BAD_ARGS 折抵金額與張數不符'; end if;
  if v_paid <> greatest(0, v_deal - v_vamt) then raise exception 'GRANT.BAD_ARGS 實收與折抵後金額不符'; end if;
  if v_inst then
    v_n := coalesce(nullif(p->>'installCount','')::int, 0);
    if v_n < 2 or v_n > 24 or jsonb_typeof(p->'installment') <> 'object'
       or jsonb_array_length(p->'installment'->'segments') <> v_n or jsonb_array_length(p->'installment'->'amounts') <> v_n then
      raise exception 'GRANT.BAD_ARGS 分期結構不正確'; end if;
    for v_i in 0..v_n-1 loop
      v_seg := v_seg + (p->'installment'->'segments'->>v_i)::int;
      v_amt := v_amt + (p->'installment'->'amounts'->>v_i)::numeric;
    end loop;
    if v_seg <> v_total then raise exception 'GRANT.BAD_ARGS 各期堂數加總與總堂數不符'; end if;
    if v_amt <> v_deal then raise exception 'GRANT.BAD_ARGS 各期金額加總與成交金額不符'; end if;
    if v_first <> (p->'installment'->'amounts'->>0)::numeric then raise exception 'GRANT.BAD_ARGS 首期金額與分期表不符'; end if;
    if coalesce(nullif(p->>'unlocked','')::int, -1) <> (p->'installment'->'segments'->>0)::int then raise exception 'GRANT.BAD_ARGS 開通堂數與首期堂數不符'; end if;
    v_base_sessions := (p->'installment'->'segments'->>0)::int; v_base_amt := (p->'installment'->'amounts'->>0)::numeric;
  else
    if p->'installment' is not null and jsonb_typeof(p->'installment') <> 'null' then raise exception 'GRANT.BAD_ARGS 一次付清不應帶分期表'; end if;
    if coalesce(nullif(p->>'unlocked','')::int, v_total) <> v_total then raise exception 'GRANT.BAD_ARGS 一次付清應全數開通'; end if;
    v_base_sessions := v_total; v_base_amt := v_deal;
  end if;
  if v_vn > 0 then
    v_vt := public.fn_voucher_type_of(p->'plan'->>'ticket_type_id');
    if v_vt is null then raise exception 'GRANT.BAD_ARGS 這個票種不能使用折抵券'; end if;
    if v_vt = 'tt-discount-pt300' and v_vn > floor(v_base_sessions / 4.0) then
      raise exception 'GRANT.VOUCHER_RULE 教練課每 4 堂可折抵 1 張：這一期 % 堂最多 % 張，本次要 % 張', v_base_sessions, floor(v_base_sessions / 4.0)::int, v_vn; end if;
    if v_vn > floor(v_base_amt / 300.0) then
      raise exception 'GRANT.VOUCHER_RULE 這一期的金額 % 只吸收得了 % 張折抵券，本次要 % 張', v_base_amt, floor(v_base_amt / 300.0)::int, v_vn; end if;
  end if;
end $f$;

-- 守門觸發器（SECURITY INVOKER）需要讀受 RLS 保護的表（單據、操作紀錄）；以純查詢的 SECURITY DEFINER 輔助函式回答，
-- 只回布林值、不回任何內容。角色判斷本身（fn_is_rpc_context）仍是 SECURITY INVOKER。
create or replace function public.fn_grant_lookup(p_kind text, p_a text, p_b text default null) returns boolean
language plpgsql stable security definer set search_path to 'public','pg_temp' as $f$
begin
  if p_kind = 'op_ticket_today_open' then
    return exists (select 1 from grant_ops o where o.ticket_id = p_a
                    and not exists (select 1 from grant_undos u where u.op_id = o.op_id)
                    and (o.created_at at time zone 'Asia/Taipei')::date = (now() at time zone 'Asia/Taipei')::date);
  elsif p_kind = 'op_ticket' then return exists (select 1 from grant_ops where ticket_id = p_a);
  elsif p_kind = 'op_purchase' then return exists (select 1 from grant_ops where purchase_id = p_a);
  elsif p_kind = 'contract_flow2' then
    return exists (select 1 from ticket_grant_requests r where r.contract_id = p_a and r.flow_ver = 2)
        or exists (select 1 from grant_ops o join ticket_grant_requests r on r.id = o.request_id where r.contract_id = p_a);
  elsif p_kind = 'open_req_type' then
    return exists (select 1 from ticket_grant_requests r where r.flow_ver = 2 and r.status = 'pending'
                    and r.member_id = p_a and r.payload->'plan'->>'ticket_type_id' = p_b);
  elsif p_kind = 'req_exists' then return exists (select 1 from ticket_grant_requests where id = p_a);
  elsif p_kind = 'ticket_exists' then return exists (select 1 from member_tickets where id = p_a);
  elsif p_kind = 'pro_category' then
    return coalesce((select category::text from ticket_types where id = p_a) in ('私人教練','運動按摩'), false);
  end if;
  return false;
end $f$;

-- ⑥ 守門（SECURITY INVOKER；只擋 authenticated／anon；legacy 模式不擋，paused 全擋，enforce 依規則擋）-----------
create or replace function public.fn_grant_guard_msg(p_what text) returns text
language sql immutable security invoker set search_path to 'public','pg_temp'
as $f$ select '舊版頁面已停用「' || p_what || '」，請重新整理頁面更新到最新版後再試（GRANT.USE_RPC，這次沒有任何變更）' $f$;

-- G1 待審核單
create or replace function public.fn_guard_requests() returns trigger
language plpgsql security invoker set search_path to 'public','pg_temp' as $g$
declare m text; k text; o jsonb; n jsonb;
begin
  if public.fn_is_rpc_context() then
    if tg_op = 'DELETE' then return old; end if; return new;
  end if;
  m := public.fn_grant_mode();
  if m = 'legacy' then
    if tg_op = 'DELETE' then return old; end if; return new;
  end if;
  if m = 'paused' then
    raise exception 'GRANT.PAUSED 結帳系統正在升級切換，請稍候幾分鐘再試（這次沒有任何變更）';
  end if;
  if tg_op = 'INSERT' then
    if public.fn_grant_lookup('req_exists', new.id) then return new; end if;   -- upsert 的既有列走比對
    raise exception '%', public.fn_grant_guard_msg('建立待審核單');
  elsif tg_op = 'DELETE' then
    raise exception '%', public.fn_grant_guard_msg('刪除待審核單');
  else
    if coalesce(old.flow_ver,0) = 2 or coalesce(new.flow_ver,0) = 2 then
      o := to_jsonb(old); n := to_jsonb(new);
      foreach k in array array['status','payload','amount','ticket_id','contract_id','member_id','issued_at',
                               'reviewed_by','reviewed_at','filled_by','filled_at','hold_state','flow_ver','signed_snapshot','cancel_reason'] loop
        if (o->k) is distinct from (n->k) then
          raise exception '%', public.fn_grant_guard_msg('修改待審核單（'||k||'）');
        end if;
      end loop;
    end if;
    return new;
  end if;
end $g$;
drop trigger if exists trg_guard_requests on public.ticket_grant_requests;
create trigger trg_guard_requests before insert or update or delete on public.ticket_grant_requests
  for each row execute function public.fn_guard_requests();

-- G2 折抵券餘額（tt-discount-%）：非 RPC 情境下不可改 sessions_remaining、不可進出 used_up
-- G3 購買型新票：私人教練／運動按摩類，或該會員有 flow_ver=2 的同票種待結帳單
-- G5 當天新結帳的票不可被舊路徑標成 refunded
create or replace function public.fn_guard_tickets() returns trigger
language plpgsql security invoker set search_path to 'public','pg_temp' as $g$
declare m text; v_hit boolean;
begin
  if public.fn_is_rpc_context() then
    if tg_op = 'DELETE' then return old; end if; return new;
  end if;
  m := public.fn_grant_mode();
  if m = 'legacy' then
    if tg_op = 'DELETE' then return old; end if; return new;
  end if;
  if tg_op = 'UPDATE' then
    if m = 'paused' and (coalesce(new.ticket_type_id,'') like 'tt-discount-%'
                         or public.fn_grant_lookup('op_ticket', new.id)) then
      raise exception 'GRANT.PAUSED 結帳系統正在升級切換，請稍候幾分鐘再試（這次沒有任何變更）';
    end if;
    if coalesce(old.ticket_type_id,'') like 'tt-discount-%'
       and (new.sessions_remaining is distinct from old.sessions_remaining
            or ((new.status::text = 'used_up') is distinct from (old.status::text = 'used_up'))) then
      raise exception '%', public.fn_grant_guard_msg('調整折抵券張數');
    end if;
    if new.status::text = 'refunded' and old.status::text <> 'refunded'
       and public.fn_grant_lookup('op_ticket_today_open', new.id) then
      raise exception '%', public.fn_grant_guard_msg('退回當天新結帳的票券');
    end if;
    return new;
  elsif tg_op = 'INSERT' then
    if coalesce(new.source,'') = 'purchase' and not public.fn_grant_lookup('ticket_exists', new.id)
       and coalesce(new.ticket_type_id,'') not like 'tt-discount-%' then
      v_hit := public.fn_grant_lookup('pro_category', new.ticket_type_id)
            or public.fn_grant_lookup('open_req_type', new.member_id, new.ticket_type_id);
      if v_hit and m = 'paused' then
        raise exception 'GRANT.PAUSED 結帳系統正在升級切換，請稍候幾分鐘再試（這次沒有任何變更）';
      elsif v_hit then
        raise exception '%', public.fn_grant_guard_msg('發放購買型票券');
      end if;
    end if;
    return new;
  else
    return old;
  end if;
end $g$;
drop trigger if exists trg_guard_tickets on public.member_tickets;
create trigger trg_guard_tickets before insert or update on public.member_tickets
  for each row execute function public.fn_guard_tickets();

-- G4 購買紀錄／合約刪除：被 grant_ops 或 flow_ver=2 單引用者，非 RPC 情境一律拒絕
create or replace function public.fn_guard_deletes() returns trigger
language plpgsql security invoker set search_path to 'public','pg_temp' as $g$
declare m text; v_hit boolean := false;
begin
  if public.fn_is_rpc_context() then return old; end if;
  m := public.fn_grant_mode();
  if m = 'legacy' then return old; end if;
  if tg_table_name = 'purchases' then
    v_hit := public.fn_grant_lookup('op_purchase', old.id);
  else
    v_hit := public.fn_grant_lookup('contract_flow2', old.id);
  end if;
  if m = 'paused' and v_hit then
    raise exception 'GRANT.PAUSED 結帳系統正在升級切換，請稍候幾分鐘再試（這次沒有任何變更）';
  end if;
  if v_hit then raise exception '%', public.fn_grant_guard_msg('刪除新結帳的收款或合約'); end if;
  return old;
end $g$;
drop trigger if exists trg_guard_purchases_del on public.purchases;
create trigger trg_guard_purchases_del before delete on public.purchases
  for each row execute function public.fn_guard_deletes();
drop trigger if exists trg_guard_contracts_del on public.contracts;
create trigger trg_guard_contracts_del before delete on public.contracts
  for each row execute function public.fn_guard_deletes();

-- ⑦ RPC ----------------------------------------------------------------------------------------
-- 結果碼一律以「CODE 中文說明」丟出（同 fn_lottery_award 慣例）；全部：驗在職＋角色→驗閘門→驗資料歸屬。

-- put：建立／修改待結帳單並預留（p_qty＝折抵券張數；0＝釋放）
create or replace function public.fn_grant_request_put(p_op text, p_request jsonb, p_qty integer, p_type text)
returns jsonb
language plpgsql security definer set search_path to 'public','pg_temp' as $f$
declare v_actor text; v_id text; v_mem text; v_old public.ticket_grant_requests%rowtype; v_pay jsonb;
        v_free jsonb; v_need integer; t record; v_left integer; v_take integer; v_json jsonb; v_cid text; v_vt text;
begin
  v_actor := public.fn_grant_actor(false);
  perform public.fn_grant_gate(true);
  if p_op is null or length(p_op) < 8 then raise exception 'GRANT.BAD_ARGS 缺少操作識別'; end if;
  v_id := p_request->>'id'; v_mem := p_request->>'member_id'; v_cid := nullif(p_request->>'contract_id','');
  if v_id is null or v_mem is null then raise exception 'GRANT.BAD_ARGS 缺少單號或會員'; end if;
  if not exists (select 1 from members where id = v_mem) then raise exception 'GRANT.NO_MEMBER 找不到會員'; end if;
  v_pay := p_request->'payload';
  if v_pay is null or jsonb_typeof(v_pay) <> 'object' or v_pay->>'member_id' is distinct from v_mem then
    raise exception 'GRANT.BAD_ARGS 缺少結帳內容或內容的會員與單據不符'; end if;
  v_need := greatest(0, coalesce(p_qty,0));
  if v_need <> coalesce(nullif(v_pay->>'voucherN','')::int, 0) then raise exception 'GRANT.BAD_ARGS 預留張數與結帳內容的折抵張數不一致'; end if;
  perform public.fn_grant_check_payload(v_pay);          -- 優惠規則與數字不變式在後端把關（不信前端）
  v_vt := public.fn_voucher_type_of(v_pay->'plan'->>'ticket_type_id');
  if v_need > 0 and (p_type is null or p_type is distinct from v_vt) then raise exception 'GRANT.BAD_ARGS 券種與方案不符'; end if;
  perform pg_advisory_xact_lock(hashtextextended('grant_op:'||p_op, 0));
  if v_cid is not null then perform 1 from contracts where id = v_cid for update; end if;
  select * into v_old from ticket_grant_requests where id = v_id for update;
  if found then
    if v_old.status <> 'pending' then raise exception 'GRANT.NOT_PENDING 這筆已處理過（狀態：%）', v_old.status; end if;
    if v_old.member_id is distinct from v_mem then raise exception 'GRANT.MISMATCH 單據與會員不符'; end if;
    if v_old.contract_id is distinct from v_cid then raise exception 'GRANT.SIGNED_LOCKED 已建立的待結帳單不能更換合約'; end if;
    -- 已送簽：簽署條件鎖定，只有付款方式／拆帳／發票／備註這類欄位可以改
    if v_old.signed_snapshot is not null and public.fn_grant_signed_fields(v_pay) is distinct from v_old.signed_snapshot then
      raise exception 'GRANT.SIGNED_LOCKED 這份合約已送簽，金額、堂數、分期與折抵券張數不能再更動（請取消這筆重開並重新簽署）'; end if;
  end if;
  perform 1 from members where id = v_mem for update;
  if v_need > 0 then
    perform 1 from member_tickets where member_id = v_mem and ticket_type_id = p_type order by id for update;
    v_free := public.fn_voucher_free(v_mem, p_type, v_id);   -- 本單替換：只排除自身預留一次
    if (v_free->>'free')::int < v_need then
      raise exception 'VOUCHER.HELD 折抵券不足：可用 % 張（合格 % 張、其他待結帳合約已預留 % 張），本單需要 % 張',
        (v_free->>'free')::int, (v_free->>'eligible')::int, (v_free->>'held_other')::int, v_need;
    end if;
  end if;
  -- 釋放本單舊的 active 預留（舊列保留為 released 證據），再依到期日、id 先到先配重新預留成新世代
  update voucher_holds set status = 'released', updated_at = now(), ref_op = p_op
   where request_id = v_id and status = 'active';
  if v_need > 0 then
    v_left := v_need;
    for t in
      select id, sessions_remaining,
             sessions_remaining - coalesce((select sum(h.qty) from voucher_holds h
                                             where h.ticket_id = member_tickets.id and h.status = 'active'),0) as avail
        from member_tickets
       where member_id = v_mem and ticket_type_id = p_type and status::text = 'usable'
         and sessions_remaining > 0 and (expire_date is null or expire_date >= public.fn_tk_today())
       order by expire_date nulls last, id
    loop
      exit when v_left <= 0;
      v_take := least(v_left, t.avail);
      continue when v_take <= 0;
      insert into voucher_holds(request_id, ticket_id, gen, qty, status, ref_op)
      values (v_id, t.id, coalesce((select max(gen) from voucher_holds where request_id = v_id and ticket_id = t.id),0) + 1, v_take, 'active', p_op);
      v_left := v_left - v_take;
    end loop;
    if v_left > 0 then raise exception 'VOUCHER.HELD 折抵券分配失敗（短少 % 張），已全部復原', v_left; end if;
  end if;
  -- 只收單據的內容欄位；狀態、簽署快照、發放結果等受保護欄位一律由函式決定
  v_json := (coalesce(p_request,'{}'::jsonb) - 'status' - 'signed_snapshot' - 'ticket_id' - 'issued_at' - 'reviewed_by' - 'reviewed_at' - 'cancel_reason')
            || jsonb_build_object('flow_ver', 2, 'status', 'pending', 'hold_state', case when v_need > 0 then 'ok' else 'none' end);
  perform public.fn_grant_insert_row('ticket_grant_requests', v_json, $tail$
  on conflict (id) do update set
    member_name = excluded.member_name, plan_name = excluded.plan_name, sessions = excluded.sessions,
    amount = excluded.amount, payload = excluded.payload,
    sign_type = coalesce(excluded.sign_type, ticket_grant_requests.sign_type),
    note = excluded.note, filled_by = coalesce(excluded.filled_by, ticket_grant_requests.filled_by),
    filled_at = coalesce(excluded.filled_at, ticket_grant_requests.filled_at),
    flow_ver = 2, hold_state = excluded.hold_state
  $tail$);
  return jsonb_build_object('ok', true, 'request_id', v_id, 'held', v_need, 'actor', v_actor);
end $f$;


-- ══ 整列寫入的安全替代：只寫「JSON 有給的欄位」，沒給的欄位沿用資料庫預設值 ══
-- 原本 `insert into T select * from jsonb_populate_record(null::T, json)` 是全欄位 INSERT：JSON 沒給的欄位會被明確寫成 NULL，
-- 而不是套用欄位預設值。正式庫 member_tickets.partners（jsonb NOT NULL default '{}'）、no_refund（boolean NOT NULL default false）
-- 因此會 23502；purchases.payment_status／created_at 等也會變成 NULL（舊前端寫購買紀錄時沒給這些欄位，吃的是預設值）。
-- 這支只列出「JSON 有給、且確實是該表可寫欄位」的欄位（JSON 明確給 null 的欄位仍是明確 NULL，語意不變）；不放寬任何約束。
-- 只准寫入白名單的三張表；p_tail 只給本檔內部的 on conflict 子句使用；SECURITY INVOKER，且收回所有角色的 execute（只有本檔的 DEFINER 函式在擁有者身分下呼叫）。
create or replace function public.fn_grant_insert_row(p_table text, p_row jsonb, p_tail text default '') returns void
language plpgsql set search_path to 'public','pg_temp' as $f$
declare v_cols text;
begin
  if p_table not in ('member_tickets','purchases','ticket_grant_requests') then
    raise exception 'GRANT.BAD_ARGS 不支援的資料表 %', p_table; end if;
  if p_row is null or jsonb_typeof(p_row) <> 'object' then raise exception 'GRANT.BAD_ARGS 缺少列內容'; end if;
  select string_agg(quote_ident(a.attname), ', ' order by a.attnum) into v_cols
    from pg_attribute a
   where a.attrelid = ('public.' || quote_ident(p_table))::regclass and a.attnum > 0 and not a.attisdropped
     and a.attgenerated = '' and a.attidentity = '' and p_row ? a.attname;
  if v_cols is null then raise exception 'GRANT.BAD_ARGS 列內容沒有任何有效欄位'; end if;
  execute format('insert into public.%I (%s) select %s from jsonb_populate_record(null::public.%I, $1) %s',
                 p_table, v_cols, v_cols, p_table, coalesce(p_tail, '')) using p_row;
end $f$;

-- ══ 既有取消入口的銜接（REVIEW：不得讓舊 SECURITY DEFINER 入口繞過暫停或預留釋放；不刪原函式）══
-- 原有 fn_grant_request_cancel(text,text) 是 SECURITY DEFINER（擁有者 postgres）：在守門的判斷裡 current_user<>authenticated，
-- 會被視為「可信上下文」直接放行；若原樣留著，舊頁面或任何 authenticated 呼叫者能在 paused／enforce 下取消單據而不釋放預留。
-- 做法（精確簽章、不用 CASCADE、不刪原函式）：
--   ① 原本體逐字搬到 fn_grant_request_cancel_core（內部用；收回所有角色的 execute；只由下面兩個入口呼叫）
--   ② 二參數入口改成薄包裝（CREATE OR REPLACE：保留擁有者與 ACL）：legacy 且該單沒有有效預留 → 呼叫 core（行為與原版相同）；
--      paused → GRANT.PAUSED；enforce 或該單有有效預留 → GRANT.USE_RPC（要求改用三參數新入口）
--   ③ 新三參數入口：驗身分／閘門、鎖、釋放預留 → 再呼叫 core（沿用原版全部業務檢查：已轉成預約者不可取消、取消連動卡位、事後驗證）
create or replace function public.fn_grant_request_cancel_core(p_request_id text, p_reason text default null::text)
 returns jsonb
 language plpgsql security definer set search_path to 'public','pg_temp'
as $core$
declare
  v_cid  text;
  v_r    record;
  v_n    int;
  v_rows int;
  v_left int;
begin
  -- ⚠ 刻意沒有 exception 區塊：任何資料庫錯誤一律往外丟，整個請求中止、全部回滾，呼叫端收到的是真正的錯誤。
  --   （exception 區塊雖然也會回滾區塊內的寫入，但會把錯誤變成 ok:false 的「正常回傳」，容易被前端吞掉。）
  if not coalesce(is_staff_desk(), false) then
    return jsonb_build_object('ok', false, 'error_code', 'NOT_DESK');          -- 教練不能取消合約／申請（業務拒絕，不是資料庫錯誤）
  end if;
  select contract_id into v_cid from ticket_grant_requests where id = p_request_id;
  if not found then return jsonb_build_object('ok', false, 'error_code', 'NO_REQUEST'); end if;
  -- 鎖序：合約列 → 申請列（與直接 delete contracts 同序）
  if v_cid is not null then perform 1 from contracts where id = v_cid for update; end if;
  select * into v_r from ticket_grant_requests where id = p_request_id for update;
  if not found or v_r.contract_id is distinct from v_cid then
    raise exception 'CANCEL.REQUEST_CHANGED';                                  -- 兩次讀取之間被改過：中止，不猜
  end if;
  if v_r.status <> 'pending' then return jsonb_build_object('ok', false, 'error_code', 'NOT_PENDING'); end if;

  select count(*) into v_n from bookings
   where contract_id = v_r.contract_id and v_r.contract_id is not null
     and pending_contract is true and ticket_id is null and status::text <> 'cancelled'
     and member_id is not distinct from v_r.member_id;

  if exists (
    select 1
    from bookings
    where contract_id = v_r.contract_id
      and v_r.contract_id is not null
      and status::text <> 'cancelled'
      and not (
        pending_contract is true
        and ticket_id is null
      )
  ) then
    raise exception 'CANCEL.CONVERTED_BOOKINGS_EXIST';
  end if;

  update ticket_grant_requests
     set status = 'cancelled', cancel_reason = nullif(btrim(coalesce(p_reason, '')), ''),
         reviewed_by = current_employee_id(), reviewed_at = now()
   where id = p_request_id and status = 'pending';                                       -- 觸發連動取消卡位
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then raise exception 'CANCEL.REQUEST_NOT_UPDATED'; end if;

  -- 事後驗證：同合約不得還有「未取消的無票卡位」，否則整筆中止（例如有人用維運連線繞過守衛塞進來的）
  select count(*) into v_left from bookings
   where contract_id = v_r.contract_id and v_r.contract_id is not null
     and pending_contract is true and ticket_id is null and status::text <> 'cancelled';
  if v_left > 0 then raise exception 'CANCEL.HOLDS_REMAIN:%', v_left; end if;

  if v_r.contract_id is not null then
    delete from contracts where id = v_r.contract_id;
    get diagnostics v_rows = row_count;
    if v_rows <> 1 then raise exception 'CANCEL.CONTRACT_NOT_DELETED'; end if;
  end if;
  return jsonb_build_object('ok', true, 'cancelled_holds', v_n);
end
$core$;
revoke all on function public.fn_grant_request_cancel_core(text, text) from public, anon, authenticated, service_role;

create or replace function public.fn_grant_request_cancel(p_request_id text, p_reason text default null::text)
 returns jsonb
 language plpgsql security definer set search_path to 'public','pg_temp'
as $f$
declare v_mode text := public.fn_grant_mode();
begin
  if v_mode = 'paused' then raise exception 'GRANT.PAUSED 結帳流程暫停中，暫時不能取消待結帳單'; end if;
  if v_mode = 'enforce' or exists (select 1 from public.voucher_holds where request_id = p_request_id and status = 'active') then
    raise exception 'GRANT.USE_RPC 請改用新版取消流程（fn_grant_request_cancel 三參數版本，會一併釋放折抵券預留）';
  end if;
  return public.fn_grant_request_cancel_core(p_request_id, p_reason);   -- legacy：與原版相同
end $f$;

-- cancel（新）：取消待結帳單——釋放預留，再交給 core 做原有的取消與刪合約；已取消＝重放；已發放＝拒絕
create or replace function public.fn_grant_request_cancel(p_op text, p_request text, p_reason text)
returns jsonb
language plpgsql security definer set search_path to 'public','pg_temp' as $f$
declare v_actor text; r public.ticket_grant_requests%rowtype; v_res jsonb;
begin
  v_actor := public.fn_grant_actor(false);
  perform public.fn_grant_gate(true);
  perform pg_advisory_xact_lock(hashtextextended('grant_op:'||coalesce(p_op,p_request), 0));
  select * into r from ticket_grant_requests where id = p_request;
  if not found then raise exception 'GRANT.NO_REQUEST 找不到這筆待結帳單'; end if;
  if r.contract_id is not null then perform 1 from contracts where id = r.contract_id for update; end if;
  select * into r from ticket_grant_requests where id = p_request for update;
  if r.status = 'cancelled' then return jsonb_build_object('ok', true, 'replayed', true); end if;
  if r.status = 'issued' then raise exception 'GRANT.ALREADY_ISSUED 這筆已經發放，不能取消（請走整筆退回）'; end if;
  if r.status <> 'pending' then raise exception 'GRANT.NOT_PENDING 這筆已處理過（狀態：%）', r.status; end if;
  perform 1 from members where id = r.member_id for update;
  perform 1 from member_tickets where member_id = r.member_id and ticket_type_id like 'tt-discount-%' order by id for update;
  update voucher_holds set status = 'released', updated_at = now(), ref_op = p_op where request_id = p_request and status = 'active';
  v_res := public.fn_grant_request_cancel_core(p_request, p_reason);    -- 原有取消：轉成預約者擋下、取消連動卡位、事後驗證、刪合約；任何錯誤整筆回滾（含上面的釋放）
  if coalesce((v_res->>'ok')::boolean, false) is not true then
    raise exception 'GRANT.CANCEL_REFUSED 取消未成功（%），整筆回滾', coalesce(v_res->>'error_code', v_res::text);
  end if;
  return jsonb_build_object('ok', true, 'replayed', false, 'cancelled_holds', v_res->'cancelled_holds');
end $f$;

-- set_sign：只改簽署方式與備註（取代前端對單據整列寫入）
create or replace function public.fn_grant_request_set_sign(p_request text, p_kind text, p_note text)
returns jsonb
language plpgsql security definer set search_path to 'public','pg_temp' as $f$
declare r public.ticket_grant_requests%rowtype; c public.contracts%rowtype;
begin
  perform public.fn_grant_actor(false);
  perform public.fn_grant_gate(false);
  if p_kind not in ('undecided','remote','paper','electronic') then raise exception 'GRANT.BAD_ARGS 簽署方式不正確'; end if;
  select * into r from ticket_grant_requests where id = p_request;
  if not found then raise exception 'GRANT.NO_REQUEST 找不到這筆待結帳單'; end if;
  if r.contract_id is not null then perform 1 from contracts where id = r.contract_id for update; end if;
  select * into r from ticket_grant_requests where id = p_request for update;
  if r.status <> 'pending' then raise exception 'GRANT.NOT_PENDING 這筆已處理過（狀態：%）', r.status; end if;
  if p_kind <> 'undecided' then
    if r.payload is null then raise exception 'GRANT.BAD_ARGS 這筆沒有結帳內容，不能送簽'; end if;
    perform public.fn_grant_check_payload(r.payload);
    update ticket_grant_requests set sign_type = p_kind, note = p_note,
           signed_snapshot = public.fn_grant_signed_fields(r.payload) where id = p_request;   -- 送簽＝鎖定簽署條件
  else
    if r.contract_id is not null then
      select * into c from contracts where id = r.contract_id;
      if found and to_jsonb(c)->>'signature' is not null then
        raise exception 'GRANT.SIGNED_LOCKED 會員已經簽名，不能改回未選（要重簽請取消這筆重開）'; end if;
    end if;
    update ticket_grant_requests set sign_type = 'undecided', note = p_note, signed_snapshot = null where id = p_request;
  end if;
  return jsonb_build_object('ok', true);
end $f$;


-- adjust：人工調整折抵券張數（不得低於 active 預留；寫帳）
create or replace function public.fn_voucher_adjust(p_op text, p_ticket text, p_delta integer, p_reason text)
returns jsonb
language plpgsql security definer set search_path to 'public','pg_temp' as $f$
declare v_actor text; t public.member_tickets%rowtype; v_held integer;
begin
  v_actor := public.fn_grant_actor(false);
  perform public.fn_grant_gate(false);
  if p_delta is null or p_delta = 0 or abs(p_delta) > 100 then raise exception 'GRANT.BAD_ARGS 調整張數不正確'; end if;
  if nullif(trim(coalesce(p_reason,'')),'') is null then raise exception 'GRANT.BAD_ARGS 請填寫調整原因'; end if;
  perform pg_advisory_xact_lock(hashtextextended('grant_op:'||p_op, 0));
  select * into t from member_tickets where id = p_ticket;
  if not found or coalesce(t.ticket_type_id,'') not like 'tt-discount-%' then raise exception 'GRANT.BAD_ARGS 這不是折抵券'; end if;
  perform 1 from members where id = t.member_id for update;
  select * into t from member_tickets where id = p_ticket for update;
  select coalesce(sum(qty),0) into v_held from voucher_holds where ticket_id = p_ticket and status = 'active';
  if t.sessions_remaining + p_delta < v_held then
    raise exception 'VOUCHER.HELD 這張券有 % 張已被待結帳合約預留，不能調到 % 張以下', v_held, v_held;
  end if;
  if t.sessions_remaining + p_delta < 0 then raise exception 'GRANT.BAD_ARGS 調整後張數不能小於 0'; end if;
  update member_tickets set sessions_remaining = sessions_remaining + p_delta,
         status = case when sessions_remaining + p_delta <= 0 then 'used_up'::ticket_status
                       when status::text = 'used_up' then 'usable'::ticket_status else status end
   where id = p_ticket;
  insert into ticket_logs(id, ticket_id, action, delta, operator, note)
  values ('LG-'||substr(md5(p_op||p_ticket),1,12), p_ticket, 'adjust', p_delta, v_actor, '人工調整折抵券：'||p_reason);
  return jsonb_build_object('ok', true);
end $f$;

-- available：唯讀，給畫面顯示可用張數與占用者
create or replace function public.fn_voucher_available(p_member text, p_type text, p_exclude_request text default null)
returns jsonb
language plpgsql stable security definer set search_path to 'public','pg_temp' as $f$
declare v_free jsonb; v_hold jsonb;
begin
  perform public.fn_grant_actor(false);
  v_free := public.fn_voucher_free(p_member, p_type, p_exclude_request);
  select coalesce(jsonb_agg(jsonb_build_object('request_id', h.request_id, 'qty', h.qty,
           'member_name', r.member_name, 'plan_name', r.plan_name)), '[]'::jsonb) into v_hold
    from voucher_holds h join member_tickets t on t.id = h.ticket_id
    left join ticket_grant_requests r on r.id = h.request_id
   where h.status = 'active' and t.member_id = p_member and t.ticket_type_id = p_type
     and (p_exclude_request is null or h.request_id <> p_exclude_request);
  return v_free || jsonb_build_object('holders', v_hold);
end $f$;

-- checkout：整次結帳（見設計 §4）。直接發放時 p_request 為空。
create or replace function public.fn_grant_checkout(p_op text, p_request text, p_payload jsonb)
returns jsonb
language plpgsql security definer set search_path to 'public','pg_temp' as $f$
declare
  v_actor text; v_hash text; v_old public.grant_ops%rowtype; r public.ticket_grant_requests%rowtype;
  v_mem text; plan jsonb; v_vtype text; v_vn integer; v_vamt numeric; v_paid numeric; v_deal numeric;
  v_inst boolean; v_first numeric; v_cr numeric; v_tid text; v_pid text; v_unpaid boolean;
  v_dealrec numeric; v_tk jsonb; v_pur jsonb; t record; v_left integer; v_take integer;
  v_used jsonb := '[]'::jsonb; v_cbal numeric; v_c public.contracts%rowtype; v_free jsonb; v_cat text;
  v_total integer; v_inv jsonb; v_need_inv boolean; v_res jsonb; v_amt_paid numeric; v_hold_sum integer;
begin
  -- 1 身分、閘門、基本參數（先於任何重放）
  v_actor := public.fn_grant_actor(false);
  perform public.fn_grant_gate(true);
  if p_op is null or length(p_op) < 8 or p_payload is null then raise exception 'GRANT.BAD_ARGS 缺少操作識別或內容'; end if;
  v_mem := p_payload->>'member_id'; plan := p_payload->'plan';
  if v_mem is null or plan is null then raise exception 'GRANT.BAD_ARGS 內容不完整'; end if;
  if not exists (select 1 from members where id = v_mem) then raise exception 'GRANT.NO_MEMBER 找不到會員'; end if;
  v_hash := md5(coalesce(p_request,'') || '|' || (p_payload - 'inv')::text);
  v_inv := p_payload->'inv';      -- 只有「首次成功的那次」的發票輸入會被保存；重送帶的不同內容不會被採用
  -- 2 L0 操作鎖
  perform pg_advisory_xact_lock(hashtextextended('grant_op:'||p_op, 0));
  -- 3 L1 合約、L2 單據（先讀取關聯，再依序鎖）
  if p_request is not null then
    select * into r from ticket_grant_requests where id = p_request;
    if not found then raise exception 'GRANT.NO_REQUEST 找不到這筆待結帳單'; end if;
    if r.member_id is distinct from v_mem then raise exception 'GRANT.MISMATCH 單據與會員不符'; end if;
    if r.contract_id is not null then perform 1 from contracts where id = r.contract_id for update; end if;
    select * into r from ticket_grant_requests where id = p_request for update;
  end if;
  -- 4 L3 會員、L4 折抵券（鎖後才重讀成功結果）
  perform 1 from members where id = v_mem for update;
  perform 1 from member_tickets where member_id = v_mem and ticket_type_id like 'tt-discount-%' order by id for update;
  -- 5 鎖後重讀：同 op、或同單已有成功結果
  select * into v_old from grant_ops where op_id = p_op;
  if not found and p_request is not null then select * into v_old from grant_ops where request_id = p_request; end if;
  if found then
    if v_old.op_id = p_op and v_old.payload_hash <> v_hash then
      raise exception 'GRANT.OP_CONFLICT 同一個操作識別卻帶了不同內容，已拒絕（沒有任何變更）';
    end if;
    if v_old.member_id <> v_mem or (p_request is not null and v_old.request_id is distinct from p_request) then
      raise exception 'GRANT.MISMATCH 操作紀錄與本次會員或單據不符';
    end if;
    return v_old.result || jsonb_build_object('replayed', true,
      'jobs', coalesce((select jsonb_object_agg(kind, state) from grant_jobs where op_id = v_old.op_id), '{}'::jsonb));
  end if;
  if p_request is not null then
    if r.status = 'cancelled' then raise exception 'GRANT.CANCELLED 這筆已取消，不能結帳'; end if;
    if r.status <> 'pending' then raise exception 'GRANT.NOT_PENDING 這筆狀態為 %，不能結帳', r.status; end if;
    -- 以資料庫已保存的內容為準：呼叫者的內容（扣掉發票）必須與已保存的完全一致，之後一律只用已保存的那份
    if (p_payload - 'inv') is distinct from (r.payload - 'inv') then
      raise exception 'GRANT.PAYLOAD_MISMATCH 結帳內容與已保存的待結帳單不一致（請先儲存收款資訊再結帳；沒有任何變更）';
    end if;
    if r.signed_snapshot is not null and public.fn_grant_signed_fields(r.payload) is distinct from r.signed_snapshot then
      raise exception 'GRANT.SIGNED_LOCKED 簽署條件與送簽時不同，已拒絕（請取消這筆重開並重新簽署）';
    end if;
    p_payload := r.payload;
  end if;
  -- 6 重驗（任何失敗整筆回滾，不改金額）
  perform public.fn_grant_check_payload(p_payload);    -- 數字不變式、分期結構、折抵券規則（每 4 堂 1 張、金額吸收得了）
  plan := p_payload->'plan';
  v_total := (p_payload->>'total')::int;
  v_vn := coalesce(nullif(p_payload->>'voucherN','')::int, 0);
  v_vamt := coalesce(nullif(p_payload->>'voucherAmt','')::numeric, 0);
  v_deal := coalesce(nullif(p_payload->>'dealAmount','')::numeric, 0);
  v_paid := coalesce(nullif(p_payload->>'paidAmount','')::numeric, 0);
  v_inst := coalesce((p_payload->>'isInstall')::boolean, false);
  v_first := coalesce(nullif(p_payload->>'firstAmount','')::numeric, 0);
  v_cr := greatest(0, coalesce(nullif(p_payload->>'creditUse','')::numeric, 0));
  select category::text into v_cat from ticket_types where id = plan->>'ticket_type_id';
  if v_cat is null then raise exception 'GRANT.BAD_ARGS 找不到票種'; end if;
  if nullif(p_payload->>'plan_id','') is not null then
    perform 1 from course_plans cp where cp.id = p_payload->>'plan_id'
        and cp.ticket_type_id = plan->>'ticket_type_id'
        and coalesce(cp.sessions_base,0) + coalesce(cp.sessions_bonus,0) = v_total;
    if not found then raise exception 'GRANT.BAD_ARGS 方案內容與資料庫不符（票種或堂數）'; end if;
  end if;
  if p_request is not null and r.contract_id is not null then
    select * into v_c from contracts where id = r.contract_id;
    if v_c.signed_at is null then raise exception 'GRANT.NOT_SIGNED 合約尚未簽回'; end if;
    if coalesce(v_c.amount,0) <> v_paid then
      raise exception 'GRANT.CONTRACT_DRIFT 收款內容與已簽合約不同（合約 %、實際 %），請取消重開並重新簽署', coalesce(v_c.amount,0), v_paid;
    end if;
  end if;
  -- 折抵券
  if v_vn > 0 then
    v_vtype := public.fn_voucher_type_of(plan->>'ticket_type_id');
    if p_request is not null then
      select coalesce(sum(h.qty),0) into v_hold_sum from voucher_holds h
        join member_tickets mt on mt.id = h.ticket_id
       where h.request_id = p_request and h.status = 'active' and mt.member_id = v_mem
         and mt.ticket_type_id = v_vtype and mt.status::text = 'usable' and mt.sessions_remaining >= h.qty
         and (mt.expire_date is null or mt.expire_date >= public.fn_tk_today());
      if v_hold_sum < v_vn then
        raise exception 'VOUCHER.INSUFFICIENT 折抵券預留不足（預留 % 張、需要 % 張；可能已過期、被調整或被取消），整筆已停止，金額沒有更動', v_hold_sum, v_vn;
      end if;
    else
      v_free := public.fn_voucher_free(v_mem, v_vtype, null);
      if (v_free->>'free')::int < v_vn then
        raise exception 'VOUCHER.INSUFFICIENT 折抵券不足：可用 % 張（其他待結帳合約已預留 % 張），需要 % 張，整筆已停止',
          (v_free->>'free')::int, (v_free->>'held_other')::int, v_vn;
      end if;
    end if;
  end if;
  -- 儲值金
  if v_cr > 0 then
    select coalesce(credit_balance,0) into v_cbal from members where id = v_mem;
    if v_cbal < v_cr then raise exception 'CREDIT.INSUFFICIENT 儲值金只剩 %，要折抵 %，整筆已停止', v_cbal, v_cr; end if;
  end if;
  -- 7 寫入（ID 由 op 決定性產生）
  v_tid := 'TK-' || p_op; v_pid := 'PUR-' || p_op;
  v_unpaid := coalesce(p_payload->>'payment_status','') = 'unpaid';
  /* 待付款＝錢還沒到，發放當下不記營收（2026-08-31 陳瀚竣案例，沿用原邏輯）——
       03:42 發放（未付款）→ amount_paid 5,200、purchases 也記 5,200
       03:48 按〔收款〕$5,200 → amount_paid 變 10,400，又多一筆收款紀錄
     錢什麼時候到、帳就記在哪一天（0828 定案），所以未付款一律先記 0（票券與購買紀錄同口徑）。 */
  v_amt_paid := case when v_unpaid then 0
                     else greatest(0, (case when v_inst then greatest(0, v_first - v_vamt) else v_paid end) - v_cr) end;
  v_tk := jsonb_build_object('id', v_tid, 'member_id', v_mem, 'ticket_type_id', plan->>'ticket_type_id',
    'source_plan_id', nullif(p_payload->>'plan_id',''), 'plan_name', plan->>'name', 'format', nullif(plan->>'format',''),
    'source', 'purchase', 'unit_price', coalesce(nullif(p_payload->>'unitPrice','')::numeric, 0),
    'amount_paid', v_amt_paid, 'purchase_date', public.fn_tk_today(), 'valid_days', nullif(plan->>'valid_days','')::int,
    'sessions_total', v_total, 'sessions_remaining', v_total,
    'unlocked_sessions', coalesce(nullif(p_payload->>'unlocked','')::int, v_total),
    'installment', p_payload->'installment', 'sale_kind', nullif(p_payload->>'sale_kind',''),
    'sold_by', nullif(p_payload->>'sold_by',''), 'status', 'usable',
    'payment_status', coalesce(nullif(p_payload->>'payment_status',''), 'paid'), 'invoice_status', 'none',
    'created_at', now());
  perform public.fn_grant_insert_row('member_tickets', v_tk);
  insert into ticket_logs(id, ticket_id, action, delta, operator, note)
  values ('LG-'||substr(md5(p_op||'grant'),1,12), v_tid, 'grant', v_total, v_actor,
          '發放（'||coalesce(plan->>'name','')||'）'||case when v_inst then '，分'||(p_payload->>'installCount')||'期・首期開通'||coalesce(p_payload->>'unlocked','')||'堂' else '' end||'｜gop:'||p_op);
  -- 折抵券：依預留逐張扣（到期日、id 先到先配）；無單時每張券只能扣「剩餘 − 他單 active 預留」；每張折抵寫一筆 deduct 帳並記入精確證據
  if v_vn > 0 then
    v_left := v_vn;
    for t in
      select mt.id as tid, h.qty as hq, mt.sessions_remaining as rem,
             mt.sessions_remaining - coalesce((select sum(h2.qty) from voucher_holds h2 where h2.ticket_id = mt.id and h2.status = 'active'),0) as avail
        from member_tickets mt
        left join voucher_holds h on h.ticket_id = mt.id and h.request_id = p_request and h.status = 'active'
       where mt.member_id = v_mem and mt.ticket_type_id = v_vtype and mt.status::text = 'usable' and mt.sessions_remaining > 0
         and (mt.expire_date is null or mt.expire_date >= public.fn_tk_today())
         and (p_request is null or h.qty is not null)
       order by mt.expire_date nulls last, mt.id
    loop
      exit when v_left <= 0;
      v_take := least(v_left, case when p_request is null then t.avail else least(t.rem, t.hq) end);
      continue when v_take <= 0;
      update member_tickets set sessions_remaining = sessions_remaining - v_take,
             status = case when sessions_remaining - v_take <= 0 then 'used_up'::ticket_status else status end
       where id = t.tid;
      if p_request is not null then
        update voucher_holds set status = 'consumed', updated_at = now(), ref_op = p_op
         where request_id = p_request and ticket_id = t.tid and status = 'active';
      end if;
      for i in 1..v_take loop
        insert into ticket_logs(id, ticket_id, action, delta, operator, note)
        values ('LG-'||substr(md5(p_op||t.tid||i::text),1,12), t.tid, 'deduct', 1, v_actor,
                '折抵 $300（購買 '||coalesce(plan->>'name','')||'）｜gop:'||p_op);
      end loop;
      v_used := v_used || jsonb_build_array(jsonb_build_object('ticket_id', t.tid, 'n', v_take));
      v_left := v_left - v_take;
    end loop;
    if v_left > 0 then raise exception 'VOUCHER.INSUFFICIENT 折抵券扣用不足（短少 % 張），整筆已復原', v_left; end if;
    if p_request is not null then   -- 本單其餘 active 預留（若有，例如修改後殘留）一併釋放
      update voucher_holds set status = 'released', updated_at = now(), ref_op = p_op where request_id = p_request and status = 'active';
    end if;
  end if;
  -- 儲值金
  if v_cr > 0 then
    update members set credit_balance = credit_balance - v_cr where id = v_mem;
    insert into member_credits(id, member_id, delta, balance_after, source, ticket_id, note, operator)
    select 'MC-'||substr(md5(p_op),1,12), v_mem, -v_cr, credit_balance, 'spend', v_tid,
           '購買折抵：'||coalesce(plan->>'name','方案')||'｜gop:'||p_op, v_actor from members where id = v_mem;
  end if;
  -- 購買紀錄
  v_dealrec := case when v_unpaid then 0
                    else greatest(0, (case when v_inst then greatest(0, v_first - v_vamt) else v_paid end) - v_cr) end;
  v_pur := jsonb_build_object('id', v_pid, 'member_id', v_mem, 'plan_id', nullif(p_payload->>'plan_id',''),
    'ticket_id', v_tid, 'plan_name', plan->>'name', 'list_price', coalesce(nullif(p_payload->>'listPrice','')::numeric, 0),
    'deal_amount', v_dealrec, 'credit_used', nullif(v_cr, 0), 'payment_method', p_payload->>'method',
    'pay_split', case when p_payload->>'method' = 'split' then
        jsonb_build_object('cash', least(v_dealrec, greatest(0, coalesce(nullif(p_payload->>'splitCash','')::numeric, 0))),
                           'transfer', v_dealrec - least(v_dealrec, greatest(0, coalesce(nullif(p_payload->>'splitCash','')::numeric, 0)))) else null end,
    'installment_count', coalesce(nullif(p_payload->>'installCount','')::int, 1), 'invoice_type', 'none',
    'coach_id', nullif(p_payload->>'sold_by',''),
    'note', coalesce(p_payload->>'note','')
            || case when v_inst then '（分期第1期／總額 $'||coalesce(p_payload->>'dealAmount','0')||'）' else '' end
            || case when v_vn > 0 then '（折抵券×'||v_vn||' −$'||v_vamt||'）' else '' end,
    'operator', v_actor, 'source', 'backoffice', 'created_at', now());
  perform public.fn_grant_insert_row('purchases', v_pur);
  -- 單據與合約
  if p_request is not null then
    update ticket_grant_requests set status = 'issued', ticket_id = v_tid, issued_at = now(), reviewed_by = v_actor,
           reviewed_at = now(), amount = case when v_inst then greatest(0, v_first - v_vamt) else v_paid end,
           payload = p_payload, flow_ver = 2, hold_state = 'ok'
     where id = p_request;
    if r.contract_id is not null then
      update contracts set ticket_id = v_tid, expire_date = null,
             note = coalesce(note||'｜','') || '發放：'||v_tid||'（'||v_actor||'）'
       where id = r.contract_id;
    end if;
  end if;
  -- 後續工作登記（發票／通知）；發票只在需要時登記，輸入不可變地存起來（回應遺失後以此恢復，不信重送內容）
  v_need_inv := v_inv is not null and jsonb_typeof(v_inv) = 'object' and coalesce(v_inv->>'mode','') <> 'none' and v_dealrec > 0;
  v_res := jsonb_build_object('ok', true, 'replayed', false, 'op_id', p_op, 'ticket_id', v_tid, 'purchase_id', v_pid,
            'request_id', p_request, 'vouchers', v_used, 'credit_used', v_cr, 'deal_rec', v_dealrec,
            'plan_name', plan->>'name', 'invoice_needed', v_need_inv, 'actor', v_actor);
  insert into grant_ops(op_id, request_id, member_id, actor, payload_hash, ticket_id, purchase_id, result)
  values (p_op, p_request, v_mem, v_actor, v_hash, v_tid, v_pid, v_res);
  if v_inv is not null and jsonb_typeof(v_inv) = 'object' then
    insert into grant_invoice_inputs(op_id, inv) values (p_op, v_inv);
  end if;
  if v_need_inv then insert into grant_jobs(op_id, kind) values (p_op, 'invoice'); end if;
  if p_request is not null then insert into grant_jobs(op_id, kind) values (p_op, 'notify'); end if;
  return v_res || jsonb_build_object('jobs', coalesce((select jsonb_object_agg(kind, state) from grant_jobs where op_id = p_op), '{}'::jsonb));
end $f$;


-- undo：精確退回。依 grant_ops.result 退券與儲值金；保留原交易；重送不重退。
create or replace function public.fn_grant_undo(p_undo_op text, p_op text)
returns jsonb
language plpgsql security definer set search_path to 'public','pg_temp' as $f$
declare v_actor text; o public.grant_ops%rowtype; u public.grant_undos%rowtype; r public.ticket_grant_requests%rowtype;
        t public.member_tickets%rowtype; e jsonb; v_cr numeric; v_cbal numeric; v_res jsonb; v_inv_state text;
        v_pur_exists boolean;
begin
  v_actor := public.fn_grant_actor(false);
  perform public.fn_grant_gate(true);
  if p_undo_op is null or length(p_undo_op) < 8 or p_op is null then raise exception 'GRANT.BAD_ARGS 缺少操作識別'; end if;
  perform pg_advisory_xact_lock(hashtextextended('grant_op:'||p_op, 0));
  select * into o from grant_ops where op_id = p_op;
  if not found then raise exception 'GRANT.NO_OP 找不到這筆結帳紀錄（舊票請用人工調整）'; end if;
  if o.request_id is not null then
    select * into r from ticket_grant_requests where id = o.request_id;
    if r.contract_id is not null then perform 1 from contracts where id = r.contract_id for update; end if;
    perform 1 from ticket_grant_requests where id = o.request_id for update;
  end if;
  perform 1 from members where id = o.member_id for update;
  perform 1 from member_tickets where member_id = o.member_id and ticket_type_id like 'tt-discount-%' order by id for update;
  -- 鎖後重讀：已退回＝重放（不重退）
  select * into u from grant_undos where op_id = p_op;
  if found then
    return u.result || jsonb_build_object('replayed', true);
  end if;
  if (o.created_at at time zone 'Asia/Taipei')::date <> public.fn_tk_today() then
    raise exception 'GRANT.NOT_TODAY 只有當天結帳的票可以整筆退回（請走票券退費流程）';
  end if;
  select * into t from member_tickets where id = o.ticket_id for update;
  if t.status::text = 'refunded' then raise exception 'GRANT.ALREADY_REFUNDED 這張票已經是退回狀態'; end if;
  -- 資格：票必須完全沒被使用（鎖後資料上判斷；拒絕時整筆不變）：沒有任何未取消的預約、沒有簽到／淨扣帳、餘額等於總堂數
  perform 1 from bookings where ticket_id = o.ticket_id order by id for update;
  if exists (select 1 from bookings b where b.ticket_id = o.ticket_id and b.status::text <> 'cancelled')
     or exists (select 1 from ticket_logs l where l.ticket_id = o.ticket_id and l.action::text in ('deduct','refund'))
     or coalesce(t.sessions_remaining,0) <> coalesce(t.sessions_total,0) then
    raise exception 'GRANT.TICKET_USED 這張票已經有預約或使用紀錄，不能整筆退回（請走票券退費流程；這次沒有任何變更）';
  end if;
  -- 分期票（已開通堂數 < 總堂數）：本次先拒絕整筆退回（整筆不變）。
  --   正式 trg_tk_quota_guard 會擋「把剩餘歸零」（使用量從 0 跳到總堂數 > 已開通）。曾試過「同時把總堂數扣掉」讓守衛放行，
  --   但歷史顯示（票券卡／預約畫面的「剩餘/總堂數」）與退費後的對帳口徑會變（0/12 變 0/0），尚未證明一致，所以不採用、也不擴大重構；
  --   分期票請走既有的票券退費／人工流程。完整開通的票不受影響。
  if coalesce(t.unlocked_sessions, t.sessions_total) < t.sessions_total then
    raise exception 'GRANT.INSTALLMENT_UNDO_REFUSED 分期票（已開通 % 堂／總 % 堂）不能用「整筆退回」，請走票券退費流程（這次沒有任何變更）', t.unlocked_sessions, t.sessions_total;
  end if;
  -- 發票先後關係：未開立（pending）→ 取消開立工作；已開立（done）→ 登記作廢工作；結果不明（claimed／unknown）→ 禁止退回
  -- 鎖住工作列後才讀狀態（與認領共用操作鎖，見 fn_grant_job_claim）
  select state into v_inv_state from grant_jobs where op_id = p_op and kind = 'invoice' for update;
  if v_inv_state in ('claimed','unknown') then
    raise exception 'GRANT.INVOICE_UNSETTLED 發票開立結果還不明確，請先到發票待確認清單核對後再退回（這次沒有任何變更）';
  end if;
  if v_inv_state = 'failed' and not exists (select 1 from grant_jobs where op_id = p_op and kind = 'invoice' and definitive_failure) then
    raise exception 'GRANT.INVOICE_UNSETTLED 發票開立失敗原因不明確，請先核對後再退回（這次沒有任何變更）';
  end if;
  if v_inv_state in ('pending','failed') then
    update grant_jobs set state = 'cancelled', updated_at = now() where op_id = p_op and kind = 'invoice';
  elsif v_inv_state = 'done' then
    insert into grant_jobs(op_id, kind) values (p_op, 'invoice_void') on conflict (op_id, kind) do nothing;
  end if;
  update grant_jobs set state = 'cancelled', updated_at = now() where op_id = p_op and kind = 'notify' and state = 'pending';
  -- 退券（精確）
  for e in select * from jsonb_array_elements(coalesce(o.result->'vouchers','[]'::jsonb)) loop
    update member_tickets set sessions_remaining = sessions_remaining + (e->>'n')::int,
           status = case when status::text = 'used_up' then 'usable'::ticket_status else status end
     where id = e->>'ticket_id' and member_id = o.member_id;
    if not found then raise exception 'GRANT.MISMATCH 找不到原本扣用的折抵券，已全部復原'; end if;
    insert into ticket_logs(id, ticket_id, action, delta, operator, note)
    values ('LG-'||substr(md5(p_undo_op||(e->>'ticket_id')),1,12), e->>'ticket_id', 'refund', (e->>'n')::int, v_actor,
            '售票整筆退回，折抵券還回｜gop:'||p_op||'｜undo:'||p_undo_op);
  end loop;
  -- 儲值金（精確）
  v_cr := coalesce((o.result->>'credit_used')::numeric, 0);
  if v_cr > 0 then
    update members set credit_balance = coalesce(credit_balance,0) + v_cr where id = o.member_id;
    insert into member_credits(id, member_id, delta, balance_after, source, ticket_id, note, operator)
    select 'MC-'||substr(md5(p_undo_op),1,12), o.member_id, v_cr, credit_balance, 'void', o.ticket_id,
           '售票整筆退回，儲值金還回｜gop:'||p_op||'｜undo:'||p_undo_op, v_actor from members where id = o.member_id;
  end if;
  -- 購買紀錄與合約（原交易與帳本保留；購買紀錄刪除是現行「誤植退回」的語意，退回紀錄記在 grant_undos）
  if o.purchase_id is not null then delete from purchases where id = o.purchase_id; end if;
  if o.request_id is not null then
    if r.contract_id is not null then delete from contracts where id = r.contract_id; end if;
    update ticket_grant_requests set status = 'cancelled', cancel_reason = '當天整筆退回（輸入錯誤）',
           reviewed_by = v_actor, reviewed_at = now() where id = o.request_id;
  end if;
  insert into ticket_logs(id, ticket_id, action, delta, operator, note)
  values ('LG-'||substr(md5(p_undo_op||'adj'),1,12), o.ticket_id, 'adjust', 0, v_actor, '售票整筆退回（當天，輸入錯誤）｜gop:'||p_op||'｜undo:'||p_undo_op);
  update member_tickets set status = 'refunded', sessions_remaining = 0 where id = o.ticket_id;
  v_res := jsonb_build_object('ok', true, 'replayed', false, 'op_id', p_op, 'undo_op', p_undo_op,
            'vouchers_returned', o.result->'vouchers', 'credit_returned', v_cr,
            'invoice_void_needed', v_inv_state = 'done', 'actor', v_actor);
  insert into grant_undos(undo_op, op_id, actor, result) values (p_undo_op, p_op, v_actor, v_res);
  return v_res;
end $f$;

-- jobs：認領／完成／清單／人工核對（發票結果不明時禁止自動再開）
create or replace function public.fn_grant_job_claim(p_op text, p_kind text) returns jsonb
language plpgsql security definer set search_path to 'public','pg_temp' as $f$
declare j public.grant_jobs%rowtype; v_tok text := md5(random()::text || clock_timestamp()::text || p_op);
        v_retry boolean;
begin
  perform public.fn_grant_actor(false);
  perform public.fn_grant_gate(false);
  perform pg_advisory_xact_lock(hashtextextended('grant_op:'||p_op, 0));   -- 與結帳／退回共用同一把操作鎖
  select coalesce(invoice_auto_retry,false) into v_retry from grant_flow_state where id = 1;
  select * into j from grant_jobs where op_id = p_op and kind = p_kind for update;
  if not found then return jsonb_build_object('claimed', false, 'reason', 'NO_JOB'); end if;
  -- 逾時的 claimed＝結果不明：轉 unknown，絕不自動重做
  if j.state = 'claimed' and j.lease_until < now() then
    update grant_jobs set state = 'unknown', claim_token = null, updated_at = now() where op_id = p_op and kind = p_kind;
    return jsonb_build_object('claimed', false, 'reason', 'UNKNOWN_NEEDS_MANUAL');
  end if;
  if j.state = 'claimed' then return jsonb_build_object('claimed', false, 'reason', 'BUSY'); end if;
  if j.state in ('done','cancelled') then return jsonb_build_object('claimed', false, 'reason', upper(j.state)); end if;
  if j.state = 'unknown' then return jsonb_build_object('claimed', false, 'reason', 'UNKNOWN_NEEDS_MANUAL'); end if;
  if j.state = 'failed' and (p_kind = 'notify' or not (j.definitive_failure and v_retry)) then
    return jsonb_build_object('claimed', false, 'reason', 'FAILED_NEEDS_MANUAL');   -- 通知至多一次；發票須有已驗證的安全重試依據（預設不自動）
  end if;
  if p_kind = 'invoice' and exists (select 1 from grant_undos where op_id = p_op) then
    update grant_jobs set state = 'cancelled', updated_at = now() where op_id = p_op and kind = p_kind;
    return jsonb_build_object('claimed', false, 'reason', 'CANCELLED');
  end if;
  update grant_jobs set state = 'claimed', claim_token = v_tok, lease_until = now() + interval '3 minutes',
         attempts = attempts + 1, updated_at = now() where op_id = p_op and kind = p_kind;
  return jsonb_build_object('claimed', true, 'token', v_tok, 'attempt', j.attempts + 1);
end $f$;

create or replace function public.fn_grant_job_finish(p_op text, p_kind text, p_token text, p_state text, p_definitive boolean, p_result jsonb)
returns jsonb
language plpgsql security definer set search_path to 'public','pg_temp' as $f$
declare j public.grant_jobs%rowtype;
begin
  perform public.fn_grant_actor(false);
  perform public.fn_grant_gate(false);
  if p_state not in ('done','failed','unknown') then raise exception 'GRANT.BAD_ARGS 狀態不正確'; end if;
  perform pg_advisory_xact_lock(hashtextextended('grant_op:'||p_op, 0));
  select * into j from grant_jobs where op_id = p_op and kind = p_kind for update;
  if not found or j.state <> 'claimed' or j.claim_token is distinct from p_token then
    raise exception 'GRANT.STALE_TOKEN 這個工作已被其他人處理或認領已失效';
  end if;
  update grant_jobs set state = p_state, claim_token = null, lease_until = null,
         definitive_failure = (p_state = 'failed' and coalesce(p_definitive,false)),
         result = p_result, updated_at = now() where op_id = p_op and kind = p_kind;
  return jsonb_build_object('ok', true, 'state', p_state);
end $f$;

-- 原交易查詢（唯讀）：回應遺失或重載後，前端先用它確認「這個 op 是否已經成功」，再決定是看原交易還是明確另建新銷售
create or replace function public.fn_grant_op_status(p_op text) returns jsonb
language plpgsql stable security definer set search_path to 'public','pg_temp' as $f$
declare o public.grant_ops%rowtype;
begin
  perform public.fn_grant_actor(false);
  select * into o from grant_ops where op_id = p_op;
  if not found then return jsonb_build_object('exists', false); end if;
  return jsonb_build_object('exists', true, 'op_id', o.op_id, 'ticket_id', o.ticket_id, 'member_id', o.member_id,
    'created_at', o.created_at, 'request_id', o.request_id, 'undone', exists (select 1 from grant_undos where op_id = o.op_id));
end $f$;

-- 結帳當下保存的發票輸入（不可變）；發票工作與偏好寫回只讀這裡，回應遺失後重送也不能換載具／抬頭
create or replace function public.fn_grant_op_input(p_op text) returns jsonb
language plpgsql stable security definer set search_path to 'public','pg_temp' as $f$
declare o public.grant_ops%rowtype; v_inv jsonb;
begin
  perform public.fn_grant_actor(false);
  select * into o from grant_ops where op_id = p_op;
  if not found then raise exception 'GRANT.NO_OP 找不到這筆結帳紀錄'; end if;
  select inv into v_inv from grant_invoice_inputs where op_id = p_op;
  return jsonb_build_object('op_id', p_op, 'member_id', o.member_id, 'ticket_id', o.ticket_id, 'purchase_id', o.purchase_id,
    'plan_name', o.result->>'plan_name', 'deal_rec', o.result->'deal_rec', 'invoice_needed', o.result->'invoice_needed', 'inv', v_inv);
end $f$;

-- 人工核對（僅管理員）：outcome＝issued（已確認外部有發票）／not_issued（已確認外部查無）／cancelled
create or replace function public.fn_grant_job_resolve(p_op text, p_kind text, p_outcome text, p_evidence text)
returns jsonb
language plpgsql security definer set search_path to 'public','pg_temp' as $f$
declare v_actor text; j public.grant_jobs%rowtype;
begin
  v_actor := public.fn_grant_actor(true);
  perform public.fn_grant_gate(false);
  if p_outcome not in ('issued','not_issued','cancelled') or nullif(trim(coalesce(p_evidence,'')),'') is null then
    raise exception 'GRANT.BAD_ARGS 請選擇核對結果並填寫依據（例如發票號碼或綠界查詢結果）';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('grant_op:'||p_op, 0));
  select * into j from grant_jobs where op_id = p_op and kind = p_kind for update;
  if not found then raise exception 'GRANT.NO_JOB 找不到這個工作'; end if;
  if j.state in ('done','cancelled') then return jsonb_build_object('ok', true, 'state', j.state, 'replayed', true); end if;
  update grant_jobs set claim_token = null, lease_until = null, updated_at = now(),
         state = case p_outcome when 'issued' then 'done' when 'cancelled' then 'cancelled' else 'pending' end,
         definitive_failure = (p_outcome = 'not_issued'),
         result = coalesce(result,'{}'::jsonb) || jsonb_build_object('resolved_by', v_actor, 'outcome', p_outcome, 'evidence', p_evidence)
   where op_id = p_op and kind = p_kind;
  return jsonb_build_object('ok', true, 'state', case p_outcome when 'issued' then 'done' when 'cancelled' then 'cancelled' else 'pending' end);
end $f$;

create or replace function public.fn_grant_jobs_open() returns jsonb
language plpgsql stable security definer set search_path to 'public','pg_temp' as $f$
begin
  perform public.fn_grant_actor(false);
  return coalesce((select jsonb_agg(jsonb_build_object('op_id', j.op_id, 'kind', j.kind, 'state',
            case when j.state = 'claimed' and j.lease_until < now() then 'unknown' else j.state end,
            'attempts', j.attempts, 'updated_at', j.updated_at, 'ticket_id', o.ticket_id, 'member_id', o.member_id)
          order by j.updated_at)
          from grant_jobs j join grant_ops o on o.op_id = j.op_id
         where j.state not in ('done','cancelled') and j.kind <> 'notify'), '[]'::jsonb);
end $f$;

-- 孤兒合約（舊版建單殘留）：唯讀清單，不自動刪
create or replace function public.fn_grant_orphan_contracts() returns jsonb
language plpgsql stable security definer set search_path to 'public','pg_temp' as $f$
begin
  perform public.fn_grant_actor(true);
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'member_id', to_jsonb(c)->>'member_id', 'created_at', to_jsonb(c)->>'created_at'))
    from contracts c
   where c.ticket_id is null and c.signed_at is null
     and not exists (select 1 from ticket_grant_requests r where r.contract_id = c.id)
     and coalesce((to_jsonb(c)->>'created_at')::timestamptz, now()) < now() - interval '1 day'), '[]'::jsonb);
end $f$;

-- 切換：legacy／paused／enforce（僅管理員）。→ enforce 前必須沒有 flow_ver 為空的 pending 單（須先完成 backfill_apply 的升級）
create or replace function public.fn_grant_flow_set(p_mode text) returns jsonb
language plpgsql security definer set search_path to 'public','pg_temp' as $f$
declare v_actor text; v_old text; v_n integer; v_holds integer;
begin
  v_actor := public.fn_grant_actor(true);
  if p_mode not in ('legacy','paused','enforce') then raise exception 'GRANT.BAD_ARGS 模式不正確'; end if;
  select mode into v_old from grant_flow_state where id = 1 for update;
  if p_mode = 'enforce' then
    select count(*) into v_n from ticket_grant_requests where status = 'pending' and coalesce(flow_ver,0) <> 2;
    if v_n > 0 then raise exception 'GRANT.UPGRADE_PENDING 還有 % 筆舊的待結帳單尚未升級（請先完成既有單據的補預留／標記）', v_n; end if;
  end if;
  if p_mode = 'legacy' then
    select count(*) into v_holds from voucher_holds where status = 'active';
    select count(*) into v_n from ticket_grant_requests where status = 'pending' and flow_ver = 2;
    if v_holds > 0 or v_n > 0 then
      raise exception 'GRANT.ROLLBACK_BLOCKED 還有 % 筆有效預留、% 筆新流程待結帳單，不能切回舊流程（請先取消或結帳）', v_holds, v_n;
    end if;
  end if;
  update grant_flow_state set mode = p_mode, changed_at = now(), changed_by = v_actor where id = 1;
  return jsonb_build_object('ok', true, 'from', v_old, 'to', p_mode);
end $f$;

-- 既有單據：盤點（乾跑）與套用（鎖內重核對）；解決衝突（人工指定）
-- 分類以「會員＋券種」為群；供給＝合格券張數；需求＝各單 voucherN 扣自身 active 預留
create or replace function public.fn_grant_backfill_classify(p_member text, p_type text) returns jsonb
language plpgsql stable security definer set search_path to 'public','pg_temp' as $f$
declare v_supply integer; v_demand integer := 0; v_cnt integer := 0; r record; v_own integer; v_list jsonb := '[]'::jsonb;
        v_class text; v_nvn integer; v_bad boolean := false;
begin
  select coalesce(sum(sessions_remaining),0) into v_supply from member_tickets
   where member_id = p_member and ticket_type_id = p_type and status::text = 'usable' and sessions_remaining > 0
     and (expire_date is null or expire_date >= public.fn_tk_today());
  for r in
    select id, payload, requested_at from ticket_grant_requests
     where status = 'pending' and member_id = p_member
       and coalesce((payload->>'voucherN')::int,0) > 0
       and public.fn_voucher_type_of(payload->'plan'->>'ticket_type_id') = p_type
     order by requested_at, id
  loop
    select coalesce(sum(h.qty),0) into v_own from voucher_holds h
      join member_tickets t on t.id = h.ticket_id
     where h.request_id = r.id and h.status = 'active' and t.member_id = p_member and t.ticket_type_id = p_type
       and t.status::text = 'usable' and t.sessions_remaining >= h.qty and (t.expire_date is null or t.expire_date >= public.fn_tk_today());
    v_nvn := greatest(0, (r.payload->>'voucherN')::int - v_own);
    v_demand := v_demand + v_nvn; v_cnt := v_cnt + 1;
    v_list := v_list || jsonb_build_array(jsonb_build_object('request_id', r.id, 'need', v_nvn, 'own', v_own));
  end loop;
  -- 他群已預留在供給上的量（非本群單據的 active 預留）要先扣
  select v_supply - coalesce(sum(h.qty),0) into v_supply from voucher_holds h
    join member_tickets t on t.id = h.ticket_id
   where h.status = 'active' and t.member_id = p_member and t.ticket_type_id = p_type
     and h.request_id not in (select id from ticket_grant_requests where status = 'pending' and member_id = p_member)
     and t.status::text = 'usable' and t.sessions_remaining > 0 and (t.expire_date is null or t.expire_date >= public.fn_tk_today());
  v_class := case when v_cnt = 0 then 'A' when v_demand <= v_supply and v_cnt = 1 then 'B1'
                  when v_demand <= v_supply then 'B2' when v_cnt = 1 then 'D' else 'C' end;
  return jsonb_build_object('member', p_member, 'type', p_type, 'class', v_class, 'supply', v_supply,
                            'demand', v_demand, 'requests', v_list);
end $f$;

create or replace function public.fn_grant_backfill_plan() returns jsonb
language plpgsql stable security definer set search_path to 'public','pg_temp' as $f$
declare g record; v_groups jsonb := '[]'::jsonb; v_c jsonb; v_hash text; v_ids jsonb;
begin
  perform public.fn_grant_actor(true);
  for g in select distinct r.member_id, public.fn_voucher_type_of(r.payload->'plan'->>'ticket_type_id') as vt
             from ticket_grant_requests r
            where r.status = 'pending' and coalesce(r.flow_ver,0) <> 2 and coalesce((r.payload->>'voucherN')::int,0) > 0
            order by 1, 2
  loop
    continue when g.vt is null;
    v_c := public.fn_grant_backfill_classify(g.member_id, g.vt);
    v_groups := v_groups || jsonb_build_array(v_c || jsonb_build_object('hash', md5(v_c::text)));
  end loop;
  select coalesce(jsonb_agg(id order by id), '[]'::jsonb) into v_ids from ticket_grant_requests
   where status = 'pending' and coalesce(flow_ver,0) <> 2 and coalesce((payload->>'voucherN')::int,0) = 0;
  select md5(coalesce(string_agg(x->>'hash', ',' order by x->>'member', x->>'type'),'') || v_ids::text) into v_hash from jsonb_array_elements(v_groups) x;
  return jsonb_build_object('plan_hash', v_hash, 'groups', v_groups, 'no_voucher_ids', v_ids);
end $f$;


create or replace function public.fn_grant_backfill_apply(p_op text, p_plan jsonb) returns jsonb
language plpgsql security definer set search_path to 'public','pg_temp' as $f$
declare v_actor text; g record; v_c jsonb; v_cls text; v_applied jsonb := '[]'::jsonb; v_skipped jsonb := '[]'::jsonb;
        v_diff jsonb := '[]'::jsonb; q jsonb; v_left integer; t record; v_take integer; v_total integer; v_rev jsonb;
        v_conv integer := 0; v_ids text[]; v_left_pending integer; x jsonb; v_hash_now text;
begin
  v_actor := public.fn_grant_actor(true);
  if public.fn_grant_mode() <> 'paused' then raise exception 'GRANT.NEED_PAUSED 升級既有單據前必須先切到暫停模式'; end if;
  if p_plan is null or coalesce(jsonb_typeof(p_plan->'groups'),'') <> 'array' then raise exception 'GRANT.BAD_ARGS 請帶入已審查的盤點結果（fn_grant_backfill_plan 的回傳）'; end if;
  perform pg_advisory_xact_lock(hashtextextended('grant_op:'||p_op, 0));
  -- 先依序鎖：全部目標單（id）→ 會員（id）→ 券（id）
  perform 1 from ticket_grant_requests where status = 'pending' and coalesce(flow_ver,0) <> 2 order by id for update;
  perform 1 from members where id in (select member_id from ticket_grant_requests where status = 'pending') order by id for update;
  perform 1 from member_tickets where ticket_type_id like 'tt-discount-%'
       and member_id in (select member_id from ticket_grant_requests where status = 'pending') order by id for update;
  for g in select distinct r.member_id, public.fn_voucher_type_of(r.payload->'plan'->>'ticket_type_id') as vt
             from ticket_grant_requests r
            where r.status = 'pending' and coalesce(r.flow_ver,0) <> 2 and coalesce((r.payload->>'voucherN')::int,0) > 0
            order by 1, 2
  loop
    continue when g.vt is null;
    v_c := public.fn_grant_backfill_classify(g.member_id, g.vt);   -- 鎖內重新分類
    v_hash_now := md5(v_c::text);
    -- 與「已審查的快照」逐群比對：快照裡沒有這個群，或雜湊不同 → 整群跳過並回報差異（不套用）
    select e into v_rev from jsonb_array_elements(p_plan->'groups') e
     where e->>'member' = g.member_id and e->>'type' = g.vt limit 1;
    if v_rev is null then
      v_diff := v_diff || jsonb_build_array(jsonb_build_object('member', g.member_id, 'type', g.vt, 'reason', 'NOT_REVIEWED', 'current_hash', v_hash_now));
      continue;
    end if;
    if v_rev->>'hash' is distinct from v_hash_now then
      v_diff := v_diff || jsonb_build_array(jsonb_build_object('member', g.member_id, 'type', g.vt, 'reason', 'CHANGED_SINCE_REVIEW',
                  'reviewed_hash', v_rev->>'hash', 'current_hash', v_hash_now, 'current', v_c));
      continue;
    end if;
    v_cls := v_c->>'class';
    if v_cls in ('B1','B2') then
      for q in select * from jsonb_array_elements(v_c->'requests') loop
        v_total := (q->>'need')::int + (q->>'own')::int;
        update voucher_holds set status = 'released', updated_at = now(), ref_op = p_op where request_id = q->>'request_id' and status = 'active';
        v_left := v_total;
        for t in select mt.id, mt.sessions_remaining - coalesce((select sum(h.qty) from voucher_holds h where h.ticket_id = mt.id and h.status = 'active'),0) as avail
                   from member_tickets mt
                  where mt.member_id = g.member_id and mt.ticket_type_id = g.vt and mt.status::text = 'usable' and mt.sessions_remaining > 0
                    and (mt.expire_date is null or mt.expire_date >= public.fn_tk_today())
                  order by mt.expire_date nulls last, mt.id
        loop
          exit when v_left <= 0;
          v_take := least(v_left, t.avail); continue when v_take <= 0;
          insert into voucher_holds(request_id, ticket_id, gen, qty, status, ref_op)
          values (q->>'request_id', t.id, coalesce((select max(gen) from voucher_holds where request_id = q->>'request_id' and ticket_id = t.id),0) + 1, v_take, 'active', p_op);
          v_left := v_left - v_take;
        end loop;
        if v_left > 0 then raise exception 'GRANT.BACKFILL_RECHECK 補預留時供給不足，已全部復原（單 %）', q->>'request_id'; end if;
        update ticket_grant_requests set flow_ver = 2, hold_state = 'ok' where id = q->>'request_id';
      end loop;
      v_applied := v_applied || jsonb_build_array(jsonb_build_object('member', g.member_id, 'type', g.vt, 'class', v_cls));
    else   -- C／D：只標 conflict，不給任何預留，不改金額
      update ticket_grant_requests set flow_ver = 2, hold_state = 'conflict'
       where status = 'pending' and member_id = g.member_id and coalesce(flow_ver,0) <> 2
         and id in (select (e->>'request_id') from jsonb_array_elements(v_c->'requests') e);
      v_skipped := v_skipped || jsonb_build_array(jsonb_build_object('member', g.member_id, 'type', g.vt, 'class', v_cls));
    end if;
  end loop;
  -- 沒有用券（A）：只升級「已審查名單」裡仍符合條件的單
  select coalesce(array_agg(e), '{}') into v_ids from jsonb_array_elements_text(coalesce(p_plan->'no_voucher_ids','[]'::jsonb)) e;
  update ticket_grant_requests set flow_ver = 2, hold_state = 'none'
   where status = 'pending' and coalesce(flow_ver,0) <> 2 and coalesce((payload->>'voucherN')::int,0) = 0 and id = any(v_ids);
  get diagnostics v_conv = row_count;
  -- 已簽合約的單：鎖定送簽條件（沿用現況的內容；之後 put／結帳都以它為準）
  update ticket_grant_requests r set signed_snapshot = public.fn_grant_signed_fields(r.payload)
   where r.flow_ver = 2 and r.status = 'pending' and r.signed_snapshot is null and r.payload is not null
     and exists (select 1 from contracts c where c.id = r.contract_id and c.signed_at is not null);
  select count(*) into v_left_pending from ticket_grant_requests where status = 'pending' and coalesce(flow_ver,0) <> 2;
  return jsonb_build_object('ok', true, 'applied_groups', v_applied, 'conflict_groups', v_skipped, 'diff', v_diff,
                            'converted_no_voucher', v_conv, 'leftover_unupgraded_pending', v_left_pending);
end $f$;


create or replace function public.fn_grant_conflict_resolve(p_op text, p_winner text, p_note text) returns jsonb
language plpgsql security definer set search_path to 'public','pg_temp' as $f$
declare v_actor text; r public.ticket_grant_requests%rowtype; v_vtype text; v_need integer; v_free jsonb;
        t record; v_left integer; v_take integer;
begin
  v_actor := public.fn_grant_actor(true);
  perform public.fn_grant_gate(true);
  if nullif(trim(coalesce(p_note,'')),'') is null then raise exception 'GRANT.BAD_ARGS 請填寫指定原因'; end if;
  perform pg_advisory_xact_lock(hashtextextended('grant_op:'||p_op, 0));
  select * into r from ticket_grant_requests where id = p_winner for update;
  if not found or r.status <> 'pending' or coalesce(r.hold_state,'') <> 'conflict' then
    raise exception 'GRANT.NOT_CONFLICT 這筆不是待處理的衝突單'; end if;
  perform 1 from members where id = r.member_id for update;
  v_vtype := public.fn_voucher_type_of(r.payload->'plan'->>'ticket_type_id');
  perform 1 from member_tickets where member_id = r.member_id and ticket_type_id = v_vtype order by id for update;
  v_need := (r.payload->>'voucherN')::int;
  v_free := public.fn_voucher_free(r.member_id, v_vtype, p_winner);
  if (v_free->>'free')::int < v_need then
    raise exception 'VOUCHER.HELD 可用 % 張，不足 %（指定失敗，沒有任何變更）', (v_free->>'free')::int, v_need; end if;
  v_left := v_need;
  for t in select mt.id, mt.sessions_remaining - coalesce((select sum(h.qty) from voucher_holds h where h.ticket_id = mt.id and h.status = 'active'),0) as avail
             from member_tickets mt where mt.member_id = r.member_id and mt.ticket_type_id = v_vtype and mt.status::text = 'usable'
              and mt.sessions_remaining > 0 and (mt.expire_date is null or mt.expire_date >= public.fn_tk_today())
            order by mt.expire_date nulls last, mt.id
  loop
    exit when v_left <= 0; v_take := least(v_left, t.avail); continue when v_take <= 0;
    insert into voucher_holds(request_id, ticket_id, gen, qty, status, ref_op)
    values (p_winner, t.id, coalesce((select max(gen) from voucher_holds where request_id = p_winner and ticket_id = t.id),0) + 1, v_take, 'active', p_op);
    v_left := v_left - v_take;
  end loop;
  update ticket_grant_requests set hold_state = 'ok',
         note = coalesce(note||'｜','') || '衝突指定保留：'||p_note||'（'||v_actor||'）' where id = p_winner;
  return jsonb_build_object('ok', true);
end $f$;

-- ⑧ 三個非結帳建票入口（由真實來源列推導；不收整份票券內容）-------------------------------------------
-- 換票：來源＝一張 usable 的舊票＋一個方案（或自訂方案的票種／堂數／效期）。比照 _doSwapTicket：新票沿用舊票身分與金額，
-- 舊票註銷歸零，收款紀錄與合約改指向新票。
create or replace function public.fn_ticket_swap(p_op text, p_old_ticket text, p_plan_id text, p_custom jsonb, p_why text)
returns jsonb
language plpgsql security definer set search_path to 'public','pg_temp' as $f$
declare v_actor text; o public.member_tickets%rowtype; cp jsonb; v_total integer; v_new text; v_note text; v_ttid text;
        v_name text; v_pj jsonb; v_cat text; v_sess integer; v_valid integer; v_exists text;
begin
  v_actor := public.fn_grant_actor(false);
  perform public.fn_grant_gate(false);
  if p_op is null or length(p_op) < 8 then raise exception 'GRANT.BAD_ARGS 缺少操作識別'; end if;
  perform pg_advisory_xact_lock(hashtextextended('grant_op:'||p_op, 0));
  v_new := 'TK-' || p_op;
  select id into v_exists from member_tickets where id = v_new;
  if found then return jsonb_build_object('ok', true, 'replayed', true, 'ticket_id', v_new); end if;
  select * into o from member_tickets where id = p_old_ticket for update;
  if not found then raise exception 'GRANT.NO_TICKET 找不到原票券'; end if;
  if o.status::text <> 'usable' then raise exception 'GRANT.NOT_USABLE 這張票已經不是使用中的狀態'; end if;
  if coalesce(o.ticket_type_id,'') like 'tt-discount-%' then raise exception 'GRANT.BAD_ARGS 折抵券不能換方案'; end if;
  -- 未繳清／未完全開通的分期票：本次先由後端拒絕換票（整筆不變）。新票會寫成「全開通、無分期表」，等於把還沒繳的堂數直接開出來；
  --   而新票是 INSERT，正式 trg_installment_collection_guard（只管 UPDATE 追加開通）擋不住。不另做分期移轉功能。
  --   已繳清且完全開通的票（含分期票全部繳完）照常換票。
  if coalesce(o.unlocked_sessions, o.sessions_total) < o.sessions_total
     or (jsonb_typeof(o.installment) = 'object'
         and (coalesce((o.installment->>'current')::int, 1) < coalesce((o.installment->>'count')::int, 1)
              or exists (select 1 from jsonb_array_elements(coalesce(o.installment->'paid', '[]'::jsonb)) pe where pe = 'false'::jsonb))) then
    raise exception 'GRANT.INSTALLMENT_SWAP_REFUSED 這張分期票還沒繳清或還沒完全開通（已開通 % 堂／總 % 堂），本次不支援換方案（這次沒有任何變更）；請走票券退費流程', o.unlocked_sessions, o.sessions_total;
  end if;
  if p_plan_id is not null and p_plan_id <> '__custom__' then
    select to_jsonb(c) into cp from course_plans c where c.id = p_plan_id;
    if cp is null then raise exception 'GRANT.NO_PLAN 找不到方案'; end if;
    v_ttid := cp->>'ticket_type_id'; v_name := cp->>'name';
    v_total := coalesce((cp->>'sessions_base')::int,0) + coalesce((cp->>'sessions_bonus')::int,0);
    v_valid := nullif(cp->>'valid_days','')::int;
  else   -- 自訂方案：票種必須存在且與舊票同一個客群規則下可用；堂數與效期有上下限
    v_ttid := p_custom->>'ticket_type_id'; v_sess := coalesce((p_custom->>'sessions')::int,0);
    v_valid := coalesce((p_custom->>'valid_days')::int, 365); v_name := '自訂方案'; v_total := v_sess;
    if v_valid < 1 or v_valid > 3650 then raise exception 'GRANT.BAD_ARGS 效期天數不正確'; end if;
  end if;
  select category::text into v_cat from ticket_types where id = v_ttid;
  if v_cat is null or v_ttid like 'tt-discount-%' then raise exception 'GRANT.BAD_ARGS 票種不正確'; end if;
  if v_total < 1 or v_total > 1000 then raise exception 'GRANT.BAD_ARGS 堂數不正確'; end if;
  v_note := '更換方案：'||coalesce(o.plan_name,'原方案')||' → '||v_name||case when nullif(trim(coalesce(p_why,'')),'') is not null then '（'||trim(p_why)||'）' else '' end;
  v_pj := jsonb_build_object('id', v_new, 'member_id', o.member_id, 'ticket_type_id', v_ttid,
      'source_plan_id', case when p_plan_id = '__custom__' then null else p_plan_id end, 'plan_name', v_name,
      'format', case when cp is null then null else cp->>'format' end, 'source', 'purchase',
      'unit_price', case when cp is null then round(coalesce(o.amount_paid,0) / greatest(v_total,1)) else coalesce((cp->>'unit_price')::numeric,0) end,
      'amount_paid', coalesce(o.amount_paid,0), 'purchase_date', o.purchase_date, 'valid_days', v_valid,
      'sessions_total', v_total, 'sessions_remaining', v_total, 'unlocked_sessions', v_total, 'installment', null,
      'sale_kind', to_jsonb(o)->>'sale_kind', 'sold_by', to_jsonb(o)->>'sold_by', 'shared_with', to_jsonb(o)->'shared_with',
      'family_user', to_jsonb(o)->>'family_user', 'status', 'usable', 'payment_status', coalesce(o.payment_status::text,'paid'),
      'invoice_status', 'none', 'note', v_note, 'created_at', now());
  perform public.fn_grant_insert_row('member_tickets', v_pj);
  insert into ticket_logs(id, ticket_id, action, delta, operator, note)
  values ('LG-'||substr(md5(p_op||'g'),1,12), v_new, 'grant', v_total, v_actor, v_note||'（承接原票券的收款，未另行收費）');
  update member_tickets set status = 'refunded', sessions_remaining = 0, amount_paid = 0,
         note = case when coalesce(trim(note),'') <> '' then trim(note)||E'\n'||v_note else v_note end
   where id = p_old_ticket;
  insert into ticket_logs(id, ticket_id, action, delta, operator, note)
  values ('LG-'||substr(md5(p_op||'a'),1,12), p_old_ticket, 'adjust', -coalesce(o.sessions_total,0), v_actor, v_note||'（本票券註銷，不退費）');
  update purchases set ticket_id = v_new, plan_id = case when p_plan_id = '__custom__' then null else p_plan_id end,
         plan_name = v_name, note = trim(coalesce(note,'')||'【'||v_note||'｜金額與發票不變】')
   where ticket_id = p_old_ticket;
  update contracts set ticket_id = v_new where ticket_id = p_old_ticket;
  return jsonb_build_object('ok', true, 'replayed', false, 'ticket_id', v_new);
end $f$;

-- App 訂單核發：來源＝purchase_applications 一列（須為 pending 或 invoicing）＋其 course_plans；
-- 規則比照 _issueTicketsFromApp（私人教練多堂或分期一律拒絕）；票券、帳本、購買紀錄、申請單完成同一交易。
create or replace function public.fn_ticket_issue_from_app(p_op text, p_application text, p_invoice_status text, p_invoice_number text)
returns jsonb
language plpgsql security definer set search_path to 'public','pg_temp' as $f$
declare v_actor text; a jsonb; cp jsonb; v_tt text; v_cat text; v_total integer; v_new text; v_deal numeric; v_status text;
        v_unit numeric; v_ist text;
begin
  v_actor := public.fn_grant_actor(false);
  perform public.fn_grant_gate(false);
  if p_invoice_status not in ('none','issued') then raise exception 'GRANT.BAD_ARGS 發票狀態不正確'; end if;
  perform pg_advisory_xact_lock(hashtextextended('grant_op:'||p_op, 0));
  v_new := 'TK-' || p_op;
  if exists (select 1 from member_tickets where id = v_new) then return jsonb_build_object('ok', true, 'replayed', true, 'ticket_id', v_new); end if;
  select to_jsonb(x) into a from purchase_applications x where x.id = p_application for update;
  if a is null then raise exception 'GRANT.NO_APPLICATION 找不到購買申請'; end if;
  v_status := a->>'status';
  if v_status not in ('pending','invoicing') then raise exception 'GRANT.NOT_PENDING 此申請已處理（狀態：%）', v_status; end if;
  if p_invoice_status = 'none' and v_status <> 'pending' then raise exception 'GRANT.BAD_ARGS 狀態與發票選擇不符'; end if;
  if p_invoice_status = 'issued' and v_status <> 'invoicing' then raise exception 'GRANT.BAD_ARGS 狀態與發票選擇不符'; end if;
  select to_jsonb(c) into cp from course_plans c where c.id = a->>'plan_id';
  if cp is null then raise exception 'GRANT.NO_PLAN 找不到對應方案，無法發放'; end if;
  v_tt := cp->>'ticket_type_id';
  select category::text into v_cat from ticket_types where id = v_tt;
  if v_cat is null then raise exception 'GRANT.BAD_ARGS 讀不到方案票種，暫不發券'; end if;
  v_total := coalesce((cp->>'sessions_base')::int,0) + coalesce((cp->>'sessions_bonus')::int,0);
  if (v_cat = '私人教練' and v_total > 1) or coalesce((a->>'installment_count')::int,1) > 1 then
    raise exception 'GRANT.NEED_CONTRACT 此方案需完成合約與分期核對，請由標準銷售／收款審核流程辦理；本申請未發券';
  end if;
  if not exists (select 1 from members where id = a->>'member_id') then raise exception 'GRANT.NO_MEMBER 找不到會員'; end if;
  v_unit := coalesce((cp->>'unit_price')::numeric,0);
  v_deal := coalesce(nullif(a->>'list_price','')::numeric, v_unit * coalesce((cp->>'sessions_base')::int,0));
  perform public.fn_grant_insert_row('member_tickets', jsonb_build_object(
    'id', v_new, 'member_id', a->>'member_id', 'ticket_type_id', v_tt, 'source_plan_id', cp->>'id', 'plan_name', cp->>'name',
    'format', cp->>'format', 'source', 'purchase', 'unit_price', v_unit, 'amount_paid', v_deal,
    'purchase_date', public.fn_tk_today(), 'valid_days', nullif(cp->>'valid_days','')::int, 'sessions_total', v_total,
    'sessions_remaining', v_total, 'status', 'usable', 'payment_status', 'paid', 'invoice_status', p_invoice_status,
    'invoice_number', nullif(p_invoice_number,''), 'created_at', now()));
  insert into ticket_logs(id, ticket_id, action, delta, operator, note)
  values ('LG-'||substr(md5(p_op||'g'),1,12), v_new, 'grant', v_total, v_actor, '購買申請通過發放（'||(cp->>'name')||'）');
  perform public.fn_grant_insert_row('purchases', jsonb_build_object(
    'id', 'PUR-'||p_op, 'member_id', a->>'member_id', 'plan_id', cp->>'id', 'ticket_id', v_new, 'plan_name', cp->>'name',
    'list_price', v_unit * coalesce((cp->>'sessions_base')::int,0), 'deal_amount', v_deal, 'payment_method', a->>'payment_method',
    'installment_count', coalesce((a->>'installment_count')::int,1), 'note', '購買申請', 'operator', v_actor,
    'source', 'purchase_application', 'created_at', now()));
  update purchase_applications set status = 'completed', invoice_status = p_invoice_status,
         invoice_number = case when p_invoice_status = 'issued' then nullif(p_invoice_number,'') else invoice_number end,
         invoice_type = case when p_invoice_status = 'none' then 'none' else invoice_type end,
         reviewed_by = case when p_invoice_status = 'none' then v_actor else reviewed_by end,
         reviewed_at = now()
   where id = p_application;
  return jsonb_build_object('ok', true, 'replayed', false, 'ticket_id', v_new, 'member_id', a->>'member_id');
end $f$;

-- 舊系統匯入：沒有來源列可推導，故只收明確參數（不收整份票券）、僅管理員、設上下限與一致性檢查；票券內容全由函式組出
create or replace function public.fn_ticket_legacy_import(p_op text, p_member text, p_type text, p_plan_name text,
    p_total integer, p_remaining integer, p_unlocked integer, p_amount numeric, p_pay text, p_installment jsonb,
    p_purchase_date date, p_start_date date, p_expire_date date, p_note text)
returns jsonb
language plpgsql security definer set search_path to 'public','pg_temp' as $f$
declare v_actor text; v_new text; v_cat text; v_paid numeric := 0; v_n integer; v_cur integer; v_i integer;
        v_seg integer := 0; v_amt numeric := 0; v_note text;
begin
  v_actor := public.fn_grant_actor(true);
  perform public.fn_grant_gate(false);
  perform pg_advisory_xact_lock(hashtextextended('grant_op:'||p_op, 0));
  v_new := 'TK-' || p_op;
  if exists (select 1 from member_tickets where id = v_new) then return jsonb_build_object('ok', true, 'replayed', true, 'ticket_id', v_new); end if;
  if not exists (select 1 from members where id = p_member) then raise exception 'GRANT.NO_MEMBER 找不到會員'; end if;
  select category::text into v_cat from ticket_types where id = p_type;
  if v_cat is null or p_type like 'tt-discount-%' then raise exception 'GRANT.BAD_ARGS 票種不正確'; end if;
  if p_total is null or p_total < 1 or p_total > 1000 or p_remaining is null or p_remaining < 0 or p_remaining > p_total
     or p_unlocked is null or p_unlocked < 0 or p_unlocked > p_total then
    raise exception 'GRANT.BAD_ARGS 堂數不正確'; end if;
  if coalesce(p_amount,0) < 0 or coalesce(p_amount,0) > 1000000 then raise exception 'GRANT.BAD_ARGS 金額不正確'; end if;
  if p_pay not in ('paid','unpaid') then raise exception 'GRANT.BAD_ARGS 付款狀態不正確'; end if;
  if p_purchase_date is null or p_start_date is null or p_expire_date is null
     or p_purchase_date > public.fn_tk_today() or p_purchase_date < date '2015-01-01' then
    raise exception 'GRANT.BAD_ARGS 購買日、開通日、到期日不正確'; end if;
  if p_expire_date < p_start_date then raise exception 'GRANT.BAD_ARGS 到期日不能早於開通日'; end if;
  if nullif(trim(coalesce(p_plan_name,'')),'') is null or length(p_plan_name) > 80 then raise exception 'GRANT.BAD_ARGS 方案名稱不正確'; end if;
  if p_installment is not null and jsonb_typeof(p_installment) = 'object' then
    v_n := coalesce((p_installment->>'count')::int,0); v_cur := coalesce((p_installment->>'current')::int,0);
    if v_n < 2 or v_n > 24 or v_cur < 1 or v_cur > v_n
       or jsonb_array_length(p_installment->'segments') <> v_n or jsonb_array_length(p_installment->'amounts') <> v_n
       or jsonb_array_length(p_installment->'paid') <> v_n then
      raise exception 'GRANT.BAD_ARGS 分期內容不正確'; end if;
    for v_i in 0..v_n-1 loop
      v_seg := v_seg + (p_installment->'segments'->>v_i)::int;
      v_amt := v_amt + (p_installment->'amounts'->>v_i)::numeric;
      if (p_installment->'paid'->>v_i)::boolean then v_paid := v_paid + (p_installment->'amounts'->>v_i)::numeric; end if;
    end loop;
    if v_seg <> p_total or v_amt <> coalesce(p_amount,0) then raise exception 'GRANT.BAD_ARGS 分期堂數或金額加總與總額不符'; end if;
  else
    p_installment := null; v_paid := case when p_pay = 'paid' then coalesce(p_amount,0) else 0 end; v_n := 1; v_cur := 1;
  end if;
  v_note := '舊系統轉入（'||p_plan_name||'）'||case when v_n > 1 then '，共'||v_n||'期・目前第'||v_cur||'期' else '' end
            ||'，總'||p_total||'堂・剩餘'||p_remaining||'堂・開通'||p_unlocked||'堂'
            ||case when nullif(trim(coalesce(p_note,'')),'') is not null then '；'||trim(p_note) else '' end;
  perform public.fn_grant_insert_row('member_tickets', jsonb_build_object(
    'id', v_new, 'member_id', p_member, 'ticket_type_id', p_type, 'plan_name', p_plan_name, 'source', 'purchase',
    'unit_price', case when p_total > 0 then round(coalesce(p_amount,0) / p_total) else 0 end, 'amount_paid', v_paid,
    'purchase_date', p_purchase_date, 'start_date', p_start_date, 'expire_date', p_expire_date, 'valid_days', null,
    'activated_at', now(), 'sessions_total', p_total, 'sessions_remaining', p_remaining, 'unlocked_sessions', p_unlocked,
    'installment', p_installment, 'status', 'usable', 'payment_status', p_pay, 'invoice_status', 'none', 'created_at', now()));
  insert into ticket_logs(id, ticket_id, action, delta, operator, note)
  values ('LG-'||substr(md5(p_op||'g'),1,12), v_new, 'grant', p_remaining, v_actor, v_note);
  return jsonb_build_object('ok', true, 'replayed', false, 'ticket_id', v_new);
end $f$;

-- 權限：全部新 RPC 只給 authenticated（內部自己驗在職＋角色）；其餘收回
do $grant$
declare s text;
begin
  for s in
    select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname in (
       'fn_grant_request_put','fn_grant_request_cancel','fn_grant_request_set_sign','fn_voucher_adjust','fn_voucher_available',
       'fn_grant_checkout','fn_grant_undo','fn_grant_job_claim','fn_grant_job_finish','fn_grant_job_resolve','fn_grant_jobs_open',
       'fn_grant_orphan_contracts','fn_grant_flow_set','fn_grant_backfill_plan','fn_grant_backfill_apply','fn_grant_conflict_resolve',
       'fn_ticket_swap','fn_ticket_issue_from_app','fn_ticket_legacy_import','fn_grant_mode','fn_grant_lookup','fn_grant_op_input','fn_grant_op_status',
       'fn_is_rpc_context','fn_grant_guard_msg')
  loop
    execute format('revoke all on function %s from public, anon', s);
    execute format('grant execute on function %s to authenticated', s);
    if s like '%fn_grant_mode%' or s like '%fn_grant_lookup%' or s like '%fn_is_rpc_context%' or s like '%fn_grant_guard_msg%' then
      execute format('grant execute on function %s to anon', s);   -- 觸發器內以呼叫者身分評估；anon 本來不能寫，但函式需可執行以免誤報權限錯誤
    end if;
  end loop;
  for s in
    select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname in ('fn_grant_actor','fn_grant_gate','fn_voucher_free','fn_grant_backfill_classify',
       'fn_grant_evidence_guard','fn_voucher_holds_guard','fn_grant_log_guard','fn_voucher_invariant','fn_guard_requests','fn_grant_check_payload','fn_voucher_type_of','fn_grant_signed_fields',
       'fn_guard_tickets','fn_guard_deletes','fn_voucher_no_change_held','fn_grant_insert_row')
  loop
    execute format('revoke all on function %s from public, anon, authenticated', s);   -- 內部使用；觸發器以表擁有者權限觸發，不需 execute
  end loop;
  revoke all on function public.fn_grant_insert_row(text, jsonb, text) from service_role;   -- 內部用；連 service_role 也不能直接呼叫
end $grant$;

commit;
