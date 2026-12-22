-- 點驗完清理（只在測試專案執行）：把 1_setup_test.sql 加的東西全部拿掉
begin;

-- 環境識別：只有跑過 1_setup_test.sql 的測試專案才有 _mbt_shift_ids，正式庫會在這裡停下
do $$ begin
  if to_regclass('public._mbt_shift_ids') is null then raise exception '停止：沒有 _mbt_shift_ids（不是裝過點驗的測試專案）'; end if;
  if not exists(select 1 from public.employees where id='e_coach') then raise exception '停止：找不到測試帳號 e_coach'; end if;
end $$;
update public.employees set is_manager=false where id='e_coach';
-- 點驗期間教練C（當主管）新增的排班：開始前沒有、而且是他建的那幾筆（不碰其他點驗的資料）
delete from public.shifts where created_by='e_coach' and id not in (select id from public._mbt_shift_ids);
drop table public.duty_slots;
alter table public.shifts drop column if exists code, drop column if exists is_sub, drop column if exists sub_name;
drop table public._mbt_shift_ids;
commit;
