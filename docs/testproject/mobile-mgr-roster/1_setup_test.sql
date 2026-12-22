-- 手機端整合點驗：主管改班表（只在測試專案 kucvxpjatptfckhlxptj 執行，不碰正式庫）
-- 內容照正式庫現在的樣子補齊：shifts 三欄、duty_slots 表（同欄位、同權限規則、同異動紀錄觸發器），
-- 並把「教練C」暫時設成主管。點驗完跑 2_cleanup_test.sql 全部拿掉。
begin;

-- 環境識別：只有測試專案會同時符合這三點，正式庫（有 duty_slots、沒有 e_coach）會在這裡停下、什麼都不改
do $$ begin
  if to_regclass('public.duty_slots') is not null then raise exception '停止：已經有 duty_slots（正式庫或已安裝過）'; end if;
  if not exists(select 1 from public.employees where id='e_coach' and coalesce(is_manager,false)=false) then raise exception '停止：找不到測試帳號 e_coach，或它已經是主管'; end if;
  if to_regclass('public._mbt_shift_ids') is not null then raise exception '停止：上一輪沒清理（_mbt_shift_ids 還在）'; end if;
end $$;

-- 開始前的排班清單（清理時只刪點驗期間新增的那幾筆）
create table if not exists public._mbt_shift_ids as select id from public.shifts;
revoke all on public._mbt_shift_ids from anon, authenticated;

alter table public.shifts
  add column if not exists code text,
  add column if not exists is_sub boolean,
  add column if not exists sub_name text;

create table public.duty_slots(
  id text primary key,
  weekday integer,
  segment text not null,
  coach_ids jsonb default '[]'::jsonb,
  date date,
  updated_at timestamptz default now(),
  updated_by text
);
alter table public.duty_slots enable row level security;
grant select, insert, update, delete on public.duty_slots to authenticated;
grant select, insert, update, delete on public.duty_slots to service_role;

create policy duty_slots_read on public.duty_slots for select to authenticated using (
  (select is_staff_desk()) or (select is_any_staff()) or exists(select 1 from employees e
   where e.auth_id=(select auth.uid()) and coalesce(e.is_manager,false) and e.status is distinct from 'inactive'::staff_status));
create policy duty_slots_insert on public.duty_slots for insert to authenticated with check (
  (select is_staff_desk()) or exists(select 1 from employees e
   where e.auth_id=(select auth.uid()) and coalesce(e.is_manager,false) and e.status is distinct from 'inactive'::staff_status));
create policy duty_slots_update on public.duty_slots for update to authenticated using (
  (select is_staff_desk()) or exists(select 1 from employees e
   where e.auth_id=(select auth.uid()) and coalesce(e.is_manager,false) and e.status is distinct from 'inactive'::staff_status))
  with check (
  (select is_staff_desk()) or exists(select 1 from employees e
   where e.auth_id=(select auth.uid()) and coalesce(e.is_manager,false) and e.status is distinct from 'inactive'::staff_status));
create policy duty_slots_delete on public.duty_slots for delete to authenticated using (
  (select is_staff_desk()) or exists(select 1 from employees e
   where e.auth_id=(select auth.uid()) and coalesce(e.is_manager,false) and e.status is distinct from 'inactive'::staff_status));

create trigger trg_change_log after insert or delete or update on public.duty_slots
  for each row execute function fn_log_change();

-- 教練C（e_coach）暫時當主管；原本是 false，清理時改回
update public.employees set is_manager=true where id='e_coach';

commit;
