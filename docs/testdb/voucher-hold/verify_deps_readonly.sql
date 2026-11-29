-- 相依結構唯讀核對（只有 SELECT；尚未執行）。可在測試庫（暫裝前後）與——另行授權後——正式庫各跑一次，對照「結構是否一致」。
-- 目的：本案暫裝的 members.credit_balance／ticket_grant_requests.filled_*／member_credits 是依前端用法推得的最小形狀，不保證等於正式庫；用這份對照。
select 'column' as kind, c.table_name||'.'||c.column_name as obj, c.data_type||coalesce(' default '||c.column_default,'')||case when c.is_nullable='NO' then ' not null' else '' end as shape
  from information_schema.columns c
 where c.table_schema='public' and ((c.table_name='members' and c.column_name='credit_balance')
    or (c.table_name='ticket_grant_requests' and c.column_name in ('filled_by','filled_at'))
    or c.table_name in ('member_credits','invoices'))
union all
select 'table', c.relname, 'rls='||c.relrowsecurity||' force='||c.relforcerowsecurity||' acl='||coalesce(c.relacl::text,'')
  from pg_class c where c.relnamespace='public'::regnamespace and c.relname in ('member_credits','invoices','_vh_deps_manifest','lottery_ops')
union all
select 'policy', pl.tablename||'.'||pl.policyname, pl.cmd||' '||pl.roles::text||' using='||coalesce(pl.qual,'')||' check='||coalesce(pl.with_check,'')
  from pg_policies pl where pl.schemaname='public' and pl.tablename in ('member_credits','invoices')
union all
select 'function', p.oid::regprocedure::text, 'md5='||md5(pg_get_functiondef(p.oid))||' owner='||pg_get_userbyid(p.proowner)||' acl='||coalesce(p.proacl::text,'')
  from pg_proc p where p.pronamespace='public'::regnamespace and p.proname in ('fn_lottery_award','fn_lottery_fix','fn_lottery_prize','fn_lottery_ops_guard','fn_lottery_gate_tk','fn_lottery_gate_log','fn_lottery_gate_pu','gen_short_id','current_staff_role','fn_grant_request_cancel')
order by 1,2;
