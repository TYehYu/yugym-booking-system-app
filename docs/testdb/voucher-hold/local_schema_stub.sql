-- 本機 pglite 驗證專用的最小結構（不是正式／測試庫的結構；只含 migration 與測試會碰到的欄位）。
-- 目的：讓 migration 能在本機內嵌 Postgres 真的執行，驗證語法與行為。結構來源：docs/migrations/0000_baseline_schema.sql
-- 與後續 migration／前端實際寫入的欄位；與線上的差異需在測試庫驗收時核對（README §未驗證）。
create schema if not exists auth;
do $r$ begin
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin; end if;
end $r$;
create or replace function auth.uid() returns uuid language sql stable as $f$
  select nullif(nullif(current_setting('request.jwt.claims', true), '')::json->>'sub', '')::uuid $f$;

create type ticket_status as enum ('usable','used_up','expired','refunded');
create type pay_status as enum ('pending','paid','unpaid','refunded','partial');
create type invoice_status as enum ('none','issued','cloud','paper');
create type ticket_log_action as enum ('grant','deduct','refund','adjust','void');
create type staff_status as enum ('active','inactive','resigned');   -- 線上 employees.status 是 enum（Codex 前置診斷：對它做 coalesce(status,'(null)') 會 22P02）
create type ticket_category as enum ('私人教練','運動按摩','團體課','自主訓練','場租');

create table employees (id text primary key, name text, auth_id uuid, role text, status staff_status default 'active', resign_date date);
create table members (id text primary key, name text, phone text, credit_balance numeric default 0, tier_manual text, level text);
create table ticket_types (id text primary key, name text, category ticket_category not null, active boolean default true);
create table course_plans (id text primary key, ticket_type_id text, name text, sessions_base integer, sessions_bonus integer default 0,
  unit_price numeric, valid_days integer, format text);
create table member_tickets (
  id text primary key, member_id text, ticket_type_id text, source_plan_id text, plan_name text, format text,
  source text default 'purchase', purchase_date date, start_date date, expire_date date,
  sessions_total integer default 0, sessions_remaining integer default 0, status ticket_status default 'usable',
  payment_status pay_status default 'paid', invoice_status invoice_status default 'none', created_at timestamptz default now(),
  unit_price numeric default 0, amount_paid numeric default 0, unlocked_sessions integer, installment jsonb,
  invoice_number text, activated_at timestamptz, valid_days integer, sale_kind text, sold_by text, note text,
  shared_with jsonb, family_user text, partners jsonb not null default '{}'::jsonb, no_refund boolean not null default false);   -- 正式 partners／no_refund 皆 NOT NULL＋預設（Codex 正式庫唯讀核對）
create table ticket_logs (id text primary key, ticket_id text, action ticket_log_action not null, delta integer default 0,
  booking_id text, operator text, note text, created_at timestamptz default now());
create table purchases (id text primary key, member_id text, plan_id text, ticket_id text, plan_name text, list_price numeric,
  deal_amount numeric, payment_method text, installment_count integer, note text, operator text, source text default 'backoffice',
  created_at timestamptz default now(), ticket_type_id text, payment_status text default 'paid', credit_used numeric,
  pay_split jsonb, coach_id text, invoice_type text, invoice_number text);
create table member_credits (id text primary key, member_id text, delta numeric, balance_after numeric, source text,
  ticket_id text, note text, operator text, created_at timestamptz default now());
create table contracts (id text primary key, installment_signs jsonb, member_id text, member_name text, plan_name text, sessions integer, amount numeric,
  ticket_id text, signed_at timestamptz, sign_type text, signature text, note text, expire_date date, created_at timestamptz default now());
create table ticket_grant_requests (
  id text primary key, member_id text, member_name text, plan_name text, sessions integer, amount numeric, payload jsonb,
  contract_id text, sign_type text, status text not null default 'pending', requested_by text, requested_at timestamptz default now(),
  reviewed_by text, reviewed_at timestamptz, ticket_id text, issued_at timestamptz, cancel_reason text, note text,
  created_at timestamptz default now(), filled_by text, filled_at timestamptz);
create table purchase_applications (id text primary key, member_id text, plan_id text, status text, list_price numeric,
  payment_method text, installment_count integer, invoice_type text, invoice_status text, invoice_number text,
  reviewed_at timestamptz, reviewed_by text);
create table invoices (id text primary key, purchase_id text, status text);   -- 最小 stand-in，不是正式發票表
create table bookings (id text primary key, ticket_id text, status text default 'booked', contract_id text, pending_contract boolean, member_id text, category text, date date, start_time time);   -- 線上 date／start_time 為必填；⑪ 會把它們設成 NOT NULL 來驗 tests.sql 的夾具

create function is_staff_desk() returns boolean language sql stable security definer as $f$
  select exists (select 1 from employees where auth_id = auth.uid() and role in ('admin','front_desk')) $f$;
create function is_any_staff() returns boolean language sql stable security definer as $f$
  select exists (select 1 from employees where auth_id = auth.uid()) $f$;
create table installment_receipts (id text primary key, ticket_id text, terms jsonb);   -- 正式額度守衛使用；形狀由守衛本體推得
create function current_member_id() returns text language sql stable security definer set search_path to 'public','pg_temp' as $f$
  select null::text $f$;
create function current_employee_id() returns text language sql stable security definer set search_path to 'public','pg_temp' as $f$
  select id from employees where auth_id = auth.uid() limit 1 $f$;
create function current_staff_role() returns text language sql stable security definer set search_path to 'public','pg_temp' as $f$
  select role from employees where auth_id = auth.uid() limit 1 $f$;
create function gen_short_id(p text) returns text language sql volatile as $f$ select p || substr(md5(random()::text || clock_timestamp()::text), 1, 8) $f$;
create function fn_tk_today() returns date language sql stable as $f$ select (now() at time zone 'Asia/Taipei')::date $f$;   -- 與 20261116_p0e_checkin_activation.sql 的定義相同

grant usage on schema public to authenticated, anon, service_role;
grant usage on schema auth to authenticated, anon, service_role;
grant execute on function auth.uid() to authenticated, anon, service_role;
grant select, insert, update, delete on all tables in schema public to authenticated, service_role;
