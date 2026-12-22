-- 主管手機排班點驗（第二版，2026-12-22）：原狀快照＋加表。只在測試專案 kucvxpjatptfckhlxptj 執行。
-- ⚠ 未執行。要等魚太太／魚先森核准，且 Dot 核對過才跑。
-- 這支做三件事：① 把會被動到的東西整份備份到專用 schema mbt；② 記下開始時間與核對值；③ 加表、把 e_coach 暫設主管。
begin;

-- 環境識別：三點全中才繼續，否則整個交易不動
do $$ begin
  if to_regclass('public.duty_slots') is not null then raise exception '停止：已經有 duty_slots（正式庫或已安裝過）'; end if;
  if not exists(select 1 from public.employees where id='e_coach' and coalesce(is_manager,false)=false) then raise exception '停止：找不到測試帳號 e_coach，或它已經是主管'; end if;
  if to_regnamespace('mbt') is not null then raise exception '停止：上一輪的 mbt 快照還在，先處理'; end if;
end $$;

-- ① 原狀快照（專用 schema，API 讀不到）
create schema mbt;
revoke all on schema mbt from public, anon, authenticated;
create table mbt.shifts_before as select * from public.shifts;            -- 整張排班表原樣
create table mbt.employee_before as select * from public.employees where id='e_coach';  -- e_coach 整列原樣
create table mbt.meta as select now() as started_at,
  (select count(*) from public.shifts) as shifts_count,
  (select md5(coalesce(string_agg(t::text, '|' order by t.id),'')) from public.shifts t) as shifts_md5,
  (select md5((to_jsonb(t)-'updated_at')::text) from public.employees t where id='e_coach') as e_coach_md5;  -- updated_at 不算（觸發器會改）

-- ② 照正式庫補：shifts 三欄（只加不改）
alter table public.shifts
  add column code text,
  add column is_sub boolean,
  add column sub_name text;

-- ③ duty_slots 照正式庫（欄位、RLS 四條、異動紀錄觸發器、grant）
create table public.duty_slots(
  id text primary key, weekday integer, segment text not null,
  coach_ids jsonb default '[]'::jsonb, date date,
  updated_at timestamptz default now(), updated_by text);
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

-- ④ e_coach 暫設主管（原值在 mbt.employee_before）
update public.employees set is_manager=true where id='e_coach';

-- 裝完核對：結果應為 shifts_count 不變、既有每一列（原欄位）與快照相同
select (select count(*) from public.shifts) = (select shifts_count from mbt.meta) as 筆數相同,
       (select count(*) from mbt.shifts_before b join public.shifts s using(id)
         where (s.id,s.emp_id,s.date,s.start_time,s.end_time,s.hours,s.note,s.leave_type,s.leave_hours,s.created_by,s.created_at)
           is distinct from (b.id,b.emp_id,b.date,b.start_time,b.end_time,b.hours,b.note,b.leave_type,b.leave_hours,b.created_by,b.created_at)) = 0 as 既有排班沒變;
commit;
