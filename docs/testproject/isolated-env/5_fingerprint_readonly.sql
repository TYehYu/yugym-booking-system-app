-- 結構指紋（只讀）：在正式庫和獨立測試專案各跑一次，兩邊逐列比對。不改任何資料。
-- 不是只比表數：比的是每張表的欄位、RLS 開關、每條規則內容、權限、每支函式（含 security definer 與內容雜湊）、觸發器、列舉值。
-- 權限逐物件比：每張表／檢視／序列、每支函式、每個 schema，對 PUBLIC、anon、authenticated、service_role 各一列；不看總數。
-- 比對方式：兩邊結果各存成 CSV（SQL Editor 右上 Export → CSV），檔名 prod.csv、iso.csv，在 Mac 終端機跑
--   diff <(sort prod.csv) <(sort iso.csv)
-- 沒有任何輸出才算一致；有輸出就逐列寫原因，說不出原因 → 停。
-- 預期差異只有「資料」與 Supabase 自己管理的 schema；這支只看 public、hr08、hr08_priv、invlite、room_prep_v2、staff_line_rev、yugym_group_cutover。
with s(n) as (values ('public'),('hr08'),('hr08_priv'),('invlite'),('room_prep_v2'),('staff_line_rev'),('yugym_group_cutover'))
select '1 欄位' 類別, table_schema||'.'||table_name 物件, md5(string_agg(column_name||':'||udt_name||':'||is_nullable||':'||coalesce(column_default,''),',' order by ordinal_position)) 指紋
  from information_schema.columns where table_schema in (select n from s) group by 1,2
union all
select '2 RLS', n.nspname||'.'||c.relname, c.relrowsecurity::text||'/'||c.relforcerowsecurity::text
  from pg_class c join pg_namespace n on n.oid=c.relnamespace where c.relkind='r' and n.nspname in (select n from s)
union all
select '3 規則', schemaname||'.'||tablename||'.'||policyname, md5(permissive||cmd||array_to_string(roles,',')||coalesce(qual,'')||coalesce(with_check,''))
  from pg_policies where schemaname in (select n from s)
union all
select '4a 表／檢視／序列權限', n.nspname||'.'||c.relname||' → '||case a.grantee when 0 then 'PUBLIC' else a.grantee::regrole::text end,
       string_agg(a.privilege_type,',' order by a.privilege_type)
  from pg_class c join pg_namespace n on n.oid=c.relnamespace
  cross join lateral aclexplode(coalesce(c.relacl, acldefault(case when c.relkind='S' then 's' else 'r' end::"char", c.relowner))) a
  where n.nspname in (select n from s) and c.relkind in ('r','p','v','m','S','f')
    and (a.grantee=0 or a.grantee::regrole::text in ('anon','authenticated','service_role'))
  group by 1,2
union all
select '4b 函式執行權限', n.nspname||'.'||p.proname||'('||pg_get_function_identity_arguments(p.oid)||') → '||case a.grantee when 0 then 'PUBLIC' else a.grantee::regrole::text end,
       string_agg(a.privilege_type,',' order by a.privilege_type)
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
  where n.nspname in (select n from s)
    and (a.grantee=0 or a.grantee::regrole::text in ('anon','authenticated','service_role'))
  group by 1,2
union all
select '4c schema 使用權', n.nspname||' → '||case a.grantee when 0 then 'PUBLIC' else a.grantee::regrole::text end,
       string_agg(a.privilege_type,',' order by a.privilege_type)
  from pg_namespace n cross join lateral aclexplode(coalesce(n.nspacl, acldefault('n', n.nspowner))) a
  where n.nspname in (select n from s)
    and (a.grantee=0 or a.grantee::regrole::text in ('anon','authenticated','service_role'))
  group by 1,2
union all
select '5 函式', n.nspname||'.'||p.proname||'('||pg_get_function_identity_arguments(p.oid)||')', p.prosecdef::text||'/'||md5(p.prosrc)
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname in (select n from s)
union all
select '6 觸發器', c.relname||'.'||t.tgname, md5(pg_get_triggerdef(t.oid))
  from pg_trigger t join pg_class c on c.oid=t.tgrelid join pg_namespace n on n.oid=c.relnamespace where not t.tgisinternal and n.nspname in (select n from s)
union all
select '7 列舉', t.typname, string_agg(e.enumlabel,',' order by e.enumsortorder)
  from pg_type t join pg_enum e on e.enumtypid=t.oid join pg_namespace n on n.oid=t.typnamespace where n.nspname in (select n from s) group by 1,2
order by 1,2;
