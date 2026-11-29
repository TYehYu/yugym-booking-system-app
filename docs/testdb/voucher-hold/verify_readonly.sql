-- 唯讀核對（尚未執行）。只有 SELECT。測試庫 kucvxpjatptfckhlxptj；正式庫僅限讀取診斷且須先取得你的確認（先列出專案 ID 與完整 SQL）。

-- ── 前置核對（套用前）──
-- ① 折抵券不被預約引用（既有 SECURITY DEFINER 函式因此不會碰到折抵券；必須為 0）
select count(*) as vouchers_referenced_by_bookings
  from public.bookings b join public.member_tickets t on t.id = b.ticket_id
 where t.ticket_type_id like 'tt-discount-%';
-- ② 折抵券帳本只出現 grant／deduct／refund／adjust
select action, count(*) from public.ticket_logs l join public.member_tickets t on t.id = l.ticket_id
 where t.ticket_type_id like 'tt-discount-%' group by 1 order by 1;
-- ③ 必要欄位（migration 預檢會再擋一次；此處先看缺哪些）
select 'member_tickets' t, c from unnest(array['id','member_id','ticket_type_id','sessions_remaining','status','source','expire_date','sessions_total']) c
 where not exists (select 1 from information_schema.columns where table_schema='public' and table_name='member_tickets' and column_name=c)
union all select 'members', 'credit_balance' where not exists (select 1 from information_schema.columns where table_schema='public' and table_name='members' and column_name='credit_balance')
union all select 'ticket_grant_requests', c from unnest(array['filled_by','filled_at','cancel_reason','sign_type','note','issued_at','reviewed_by','reviewed_at','amount']) c
 where not exists (select 1 from information_schema.columns where table_schema='public' and table_name='ticket_grant_requests' and column_name=c)
union all select 'purchase_applications', c from unnest(array['status','invoice_status','invoice_number','invoice_type','reviewed_at','reviewed_by']) c
 where not exists (select 1 from information_schema.columns where table_schema='public' and table_name='purchase_applications' and column_name=c);
-- ③b 員工 status 的實際值（fn_grant_actor 在職白名單只收 'active'；若有其他在職值需先調整白名單）
select coalesce(status::text,'(null)') as status, count(*) from public.employees group by 1 order by 1;
-- ④ 既有 pending 單的概況（備份盤點用；正式的分類由 fn_grant_backfill_plan() 產生）
select coalesce((payload->>'voucherN')::int,0) > 0 as uses_voucher, flow_ver, count(*) from public.ticket_grant_requests where status = 'pending' group by 1,2;
-- ⑤ 既有觸發器與函式清單（確認沒有同名物件、並留存快照）
select tgname, tgrelid::regclass from pg_trigger where not tgisinternal and tgrelid in
  ('public.member_tickets'::regclass,'public.ticket_grant_requests'::regclass,'public.purchases'::regclass,'public.contracts'::regclass,'public.ticket_logs'::regclass) order by 2,1;
select p.proname, p.prosecdef, pg_get_userbyid(p.proowner) as owner from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname='public' and p.prosecdef order by 1;   -- 所有 SECURITY DEFINER 入口（逐項核對是否碰折抵券／購買型票／單據）

-- ── 套用後核對 ──
select proname, prosecdef, pg_get_userbyid(proowner) owner,
       (select string_agg(a, ',') from unnest(coalesce(proconfig,'{}')) a where a like 'search_path=%') as search_path
  from pg_proc where pronamespace = 'public'::regnamespace and (proname like 'fn_grant%' or proname like 'fn_guard%' or proname like 'fn_voucher%' or proname like 'fn_ticket_%' or proname = 'fn_is_rpc_context') order by 1;
-- 守門與輔助函式必須是 SECURITY INVOKER（prosecdef=false）：fn_is_rpc_context、fn_guard_*、fn_grant_evidence_guard、fn_voucher_holds_guard、fn_grant_log_guard、fn_grant_guard_msg
select proname from pg_proc where pronamespace='public'::regnamespace and prosecdef
   and proname in ('fn_is_rpc_context','fn_guard_requests','fn_guard_tickets','fn_guard_deletes','fn_grant_evidence_guard','fn_voucher_holds_guard','fn_grant_log_guard','fn_grant_guard_msg');   -- 必須 0 列
-- 權限：新表 authenticated 只有 select；RPC 只有 authenticated 可執行（anon／public 無）
select table_name, grantee, string_agg(privilege_type, ',' order by privilege_type) from information_schema.role_table_grants
 where table_schema='public' and table_name in ('voucher_holds','grant_ops','grant_undos','grant_jobs','grant_invoice_inputs','grant_flow_state') group by 1,2 order by 1,2;
-- 恆等式現況：每張券 active 預留 ≤ 剩餘（必須 0 列）
select h.ticket_id, sum(h.qty) held, t.sessions_remaining from public.voucher_holds h join public.member_tickets t on t.id = h.ticket_id
 where h.status='active' group by h.ticket_id, t.sessions_remaining having sum(h.qty) > t.sessions_remaining;
-- 模式
select * from public.grant_flow_state;

-- ── 回復後比對（保全式回復後，除新增物件外，業務表應與 zz_vh_pre 完全相同）──
select p.t, p.n as pre_n, c.n as now_n, p.h = c.h as same_hash from public.zz_vh_pre p join (
  select 'member_tickets' t, count(*) n, md5(coalesce(string_agg(md5(x::text), '' order by x.id),'')) h from public.member_tickets x
  union all select 'ticket_logs', count(*), md5(coalesce(string_agg(md5(x::text), '' order by x.id),'')) from public.ticket_logs x
  union all select 'purchases', count(*), md5(coalesce(string_agg(md5(x::text), '' order by x.id),'')) from public.purchases x
  union all select 'contracts', count(*), md5(coalesce(string_agg(md5(x::text), '' order by x.id),'')) from public.contracts x
  union all select 'ticket_grant_requests', count(*), md5(coalesce(string_agg(md5((to_jsonb(x) - 'flow_ver' - 'hold_state' - 'signed_amount')::text), '' order by x.id),'')) from public.ticket_grant_requests x
  union all select 'members', count(*), md5(coalesce(string_agg(md5(x::text), '' order by x.id),'')) from public.members x) c on c.t = p.t;
