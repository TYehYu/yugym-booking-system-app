/* 本機隔離測試用的最小骨架（不是 migration，正式庫不要跑）。
   只放店休與展延用得到的欄位；auth.uid() 讀 test.uid，hr08.caller_blocked() 讀 test.blocked。 */
do $$ begin perform 1; if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated; create role service_role; create role anon; end if; end $$;
create schema auth; create schema hr08; create extension if not exists btree_gist;
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('test.uid',true),'')::uuid $$;
create function hr08.caller_blocked() returns boolean language sql stable as $$ select coalesce(nullif(current_setting('test.blocked',true),'')::boolean,false) $$;
create type staff_role as enum ('admin','coach','front_desk');
create type staff_status as enum ('active','leave','inactive');
create type ticket_status as enum ('usable','used_up','expired','refunded');
create type ticket_category as enum ('私人教練','小班肌力','自主訓練','體驗','運動按摩','場租');
create type booking_status as enum ('booked','checked_in','completed','cancelled','no_show','coach_leave');
create type ticket_log_action as enum ('grant','deduct','refund','adjust','expire');
create table employees(id text primary key, auth_id uuid, name text, role staff_role not null default 'coach',
  is_manager boolean default false, status staff_status default 'active');
create table members(id text primary key, name text);
create table ticket_types(id text primary key, name text not null, category ticket_category not null);
create table bookings(id text primary key, member_id text, date date, status booking_status default 'booked',
  reward_issued boolean default false, no_show boolean, checked_in_at timestamptz,
  ticket_id text, seat_tickets jsonb, cancel_reason text);
create table member_tickets(id text primary key, member_id text, ticket_type_id text, plan_name text,
  source text default 'purchase', source_type text, source_booking_id text, purchase_date date, start_date date,
  expire_date date, sessions_total int default 0, sessions_remaining int default 0,
  status ticket_status default 'usable', extended_from date, no_refund boolean default false);
create table ticket_logs(id text primary key, ticket_id text, action ticket_log_action not null, delta int default 0,
  booking_id text, operator text, note text, created_at timestamptz default now());
create function current_employee_id() returns text language sql stable security definer as $$
  select id from employees where auth_id = auth.uid() limit 1 $$;
