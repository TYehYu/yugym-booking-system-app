-- 把魚太太在新專案 Authentication 頁建好的 5 個登入帳號，連到假員工／假會員。⚠ 未執行。
-- 只讀 auth.users 的 email 和 id，不碰密碼。
begin;
do $$ begin
  if not exists(select 1 from public.employees where id='zz-e-mgr') then raise exception '停止：不是跑過 2_seed_isolated.sql 的獨立測試專案'; end if;
end $$;
update public.employees e set auth_id=u.id from auth.users u where e.id='zz-e-admin' and u.email='zzadmin@staff.yugym.local';
update public.employees e set auth_id=u.id from auth.users u where e.id='zz-e-mgr'   and u.email='zzmgr@staff.yugym.local';
update public.employees e set auth_id=u.id from auth.users u where e.id='zz-e-c1'    and u.email='zzcoach@staff.yugym.local';
update public.employees e set auth_id=u.id from auth.users u where e.id='zz-e-desk'  and u.email='zzdesk@staff.yugym.local';
update public.members   m set auth_id=u.id from auth.users u where m.id='zz-m-1'     and u.email='0900000001@member.yugym.local';
-- 核對：5 個都要連上，少一個就整個退回
do $$ begin
  if (select count(*) from public.employees where id in ('zz-e-admin','zz-e-mgr','zz-e-c1','zz-e-desk') and auth_id is not null)
     + (select count(*) from public.members where id='zz-m-1' and auth_id is not null) <> 5
  then raise exception '停止：還有帳號沒連上，先確認 Authentication 頁的 email'; end if;
end $$;
commit;
