-- 只給本機測試用的最小結構，不是線上結構。資料全部虛構。
-- 特休相關的函式照正式庫 2026-12-26 唯讀讀到的定義抄（fn_leave_choice_is_owner、fn_leave_lock_*、
-- fn_leave_assert_admin、fn_leave_emp_eligible、fn_leave_today）；hr08 門禁用一個布林欄位代替。
do $r$ begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end $r$;
create schema auth; create schema hr08;
grant usage on schema auth, public to anon, authenticated, service_role;
create function auth.uid() returns uuid language sql stable as $$ select (nullif(current_setting('request.jwt.claims',true),'')::jsonb->>'sub')::uuid $$;
create function auth.role() returns text language sql stable as $$ select nullif(current_setting('request.jwt.claims',true),'')::jsonb->>'role' $$;
create type staff_role as enum('admin','front_desk','coach');
create type staff_status as enum('active','inactive','leave');
create type employment_type as enum('full_time','part_time','intern','contractor','partner','workstudy');
create table employees(id text primary key, auth_id uuid, name text, name_en text, role staff_role not null, status staff_status default 'active',
  employment_type employment_type default 'full_time', invite_status text, line_user_id text, line_notify boolean not null default true, blocked boolean not null default false);
create table leave_approvers(auth_uid uuid primary key, employee_id text not null unique references employees(id), active boolean not null default true);
create table leave_eligibility_marks(employee_id text primary key, status text);
create table leave_choice_cases(id text primary key, emp_id text not null references employees(id), year integer not null, basis_revision text not null,
  revision integer not null default 0, status text not null default 'pending' check(status in('pending','submitted','returned')), effective_choice text,
  unique(emp_id,year), check((status='submitted')=(effective_choice is not null)));
alter table employees enable row level security; alter table leave_choice_cases enable row level security;
-- Supabase 的預設：新函式一開始大家都能執行，release.sql 必須自己收回
alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
create function hr08.work_gate() returns void language plpgsql security definer set search_path to 'pg_catalog','pg_temp' as $$
begin if exists(select 1 from public.employees e where e.auth_id=auth.uid() and e.blocked) then raise exception 'HR08.SUSPENDED: 留職停薪期間不得執行此操作' using errcode='42501'; end if; end $$;
create function fn_leave_today() returns date language sql stable set search_path to 'public','pg_temp' as $$ select (now() at time zone 'Asia/Taipei')::date $$;
create function current_employee_id() returns text language sql stable security definer set search_path to 'public','pg_temp' as $$ select id from employees where auth_id=auth.uid() limit 1 $$;
create function is_admin() returns boolean language sql stable security definer set search_path to 'public','pg_temp' as $$ select role::text='admin' from employees where auth_id=auth.uid() limit 1 $$;
create function fn_leave_lock_emp(p_emp text) returns void language sql set search_path to 'public','pg_temp' as $$ select pg_advisory_xact_lock(hashtextextended('leave:emp:'||p_emp,0)) $$;
create function fn_leave_assert_admin() returns text language plpgsql stable security definer set search_path to 'public','pg_temp' as $$
declare v_id text := public.current_employee_id();
begin
  if auth.uid() is null or v_id is null or not coalesce(public.is_admin(),false)
     or not exists(select 1 from public.employees e where e.id=v_id and e.status::text='active') then
    raise exception 'LEAVE.FORBIDDEN: 只有在職管理員可以操作特休結算'; end if;
  return v_id;
end $$;
create function fn_leave_choice_is_owner() returns boolean language sql stable security definer set search_path to 'pg_catalog','public','pg_temp' as $$
 select count(*)=1 from public.leave_approvers a join public.employees e on e.id=a.employee_id and e.auth_id=a.auth_uid
 where a.auth_uid=auth.uid() and a.active and e.role::text='admin' and e.status::text='active' $$;
create function fn_leave_lock_actors(p_target text) returns text language plpgsql security definer set search_path to 'public','pg_temp' as $$
declare v_uid uuid:=auth.uid(); v_oid text; v_ids text[]; v_id text; r record; n int:=0; v_m text;
begin
  if v_uid is null then raise exception 'LEAVE.FORBIDDEN: 未登入'; end if;
  select employee_id into v_oid from public.leave_approvers where auth_uid=v_uid and active;
  if not found then raise exception 'LEAVE.FORBIDDEN: 只有指定的老闆可以執行此操作'; end if;
  select status into v_m from public.leave_eligibility_marks where employee_id=p_target;
  if v_m='confirmed_excluded' then raise exception 'LEAVE.NOT_APPLICABLE: 此員工不適用特休'; end if;
  if v_m='pending_review' then raise exception 'LEAVE.ELIGIBILITY_UNKNOWN: 此員工資格待確認'; end if;
  select array_agg(x order by x collate "C") into v_ids from (select distinct unnest(array[v_oid,p_target]) as x) u;
  foreach v_id in array v_ids loop
    if v_id=p_target then perform 1 from public.employees where id=v_id for update; else perform 1 from public.employees where id=v_id for share; end if;
    if not found then raise exception 'LEAVE.EMP_NOT_FOUND: 員工 % 不存在',v_id; end if;
  end loop;
  for r in select e.id,e.status::text as st,e.role::text as rl from public.employees e where e.auth_id=v_uid for share loop
    n:=n+1;
    if r.id is distinct from v_oid or r.st is distinct from 'active' or r.rl is distinct from 'admin' then raise exception 'LEAVE.FORBIDDEN: 核准人帳號映射或狀態不符'; end if;
  end loop;
  if n<>1 then raise exception 'LEAVE.FORBIDDEN: 核准人帳號映射必須恰好一列（取得 % 列）',n; end if;
  return v_oid;
end $$;
create function fn_leave_emp_eligible(p_emp text) returns jsonb language plpgsql stable security definer set search_path to 'public','pg_temp' as $$
declare e record; m record; v_t text;
begin
  select * into e from public.employees where id=p_emp;
  if not found then return jsonb_build_object('state','unknown'); end if;
  select * into m from public.leave_eligibility_marks where employee_id=p_emp;
  if found and m.status='confirmed_excluded' then return jsonb_build_object('state','excluded'); end if;
  if found and m.status='pending_review' then return jsonb_build_object('state','unknown'); end if;
  if e.role::text='front_desk' or e.invite_status is not distinct from 'pending' then return jsonb_build_object('state','excluded'); end if;
  v_t:=nullif(btrim(e.employment_type::text),'');
  if v_t is null then return jsonb_build_object('state','unknown'); end if;
  if v_t in('contractor','partner') then return jsonb_build_object('state','excluded'); end if;
  return jsonb_build_object('state','eligible');
end $$;
revoke all on function fn_leave_choice_is_owner(), fn_leave_lock_actors(text), fn_leave_assert_admin(), fn_leave_emp_eligible(text), fn_leave_lock_emp(text), fn_leave_today() from public, anon, authenticated, service_role;
insert into employees(id,auth_id,name,name_en,role,employment_type,line_user_id,line_notify) values
 ('zz-boss','00000000-0000-0000-0000-0000000000a1','老闆甲','BOSS A','admin','full_time','Uboss',true),
 ('zz-boss2','00000000-0000-0000-0000-0000000000a2','老闆乙',null,'admin','full_time','Uboss2',true),
 ('zz-admin','00000000-0000-0000-0000-0000000000a3','一般管理員',null,'admin','full_time',null,true),
 ('zz-mgr','00000000-0000-0000-0000-0000000000a4','主管',null,'coach','full_time',null,true),
 ('zz-c1','00000000-0000-0000-0000-0000000000b1','測試甲','TEST A','coach','full_time','Uc1',true),
 ('zz-c2','00000000-0000-0000-0000-0000000000b2','測試乙',null,'coach','part_time',null,true),
 ('zz-c3','00000000-0000-0000-0000-0000000000b3','測試丙',null,'coach','part_time','Uc3',false),
 ('zz-c4','00000000-0000-0000-0000-0000000000b4','測試丁',null,'coach','full_time','Uc4',true),
 ('zz-c5','00000000-0000-0000-0000-0000000000b5','測試戊',null,'coach','full_time','Uc5',true);
insert into leave_approvers(auth_uid,employee_id) values('00000000-0000-0000-0000-0000000000a1','zz-boss'),('00000000-0000-0000-0000-0000000000a2','zz-boss2');
