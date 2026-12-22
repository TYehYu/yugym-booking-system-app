-- 清理預覽（只讀，不改任何資料）：跑 2_cleanup_test.sql 之前先看它會動哪些東西
select 'e_coach 改回一般教練' as 會做的事, (select is_manager::text from public.employees where id='e_coach') as 現在
union all
select '刪掉點驗期間教練C新增的排班', count(*)::text
  from public.shifts where created_by='e_coach' and id not in (select id from public._mbt_shift_ids)
union all
select '整張 duty_slots 拿掉（筆數）', (select count(*)::text from public.duty_slots)
union all
select '不會動的排班（開始前就有的）', (select count(*)::text from public.shifts where id in (select id from public._mbt_shift_ids))
union all
select '不會動：其他人建的新排班', count(*)::text
  from public.shifts where coalesce(created_by,'')<>'e_coach' and id not in (select id from public._mbt_shift_ids);
