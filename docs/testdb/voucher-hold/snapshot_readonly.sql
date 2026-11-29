-- 環境快照（唯讀，只有一個 SELECT，不建立任何物件）。尚未執行。
-- 用途：產生「環境守門檔」所需的指紋。流程：在目標環境（先測試庫；正式庫須另行授權）唯讀執行本檔 → 結果存成 JSON → gen_guarded.js 產生守門檔。
-- 守門檔每次執行前會在目標庫重跑同一個 SELECT，逐項比對（cluster／員工／欄位／enum／觸發器完整定義＋啟用狀態／依賴與新函式本體＋owner＋ACL＋config／新表 RLS＋政策＋權限）。
-- cluster：資料庫、system_identifier（必備，由 env_pins.json 釘住）、另外「有就比」的選用識別：Supabase 專案代號（_realtime.tenants.external_id）、auth.instances.id。
--   選用識別在測試庫可能不存在或是空表：tableforest=false 時空結果仍是合法 XML（原先 tableforest=true 會得到空文件 → 2200M），讀不到就是 null，不是錯誤。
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
) as snapshot;
