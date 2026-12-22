-- 還原預覽（只讀，不改任何資料）。點驗完先跑這支，把結果貼給 Dot／魚太太核對，再決定要不要跑 3。
-- ① 本輪新增的排班清單（開始後出現、快照裡沒有的每一筆，不論誰建的）
select '本輪新增' 類別, s.id, s.leave_type, s.emp_id, s.date, s.start_time, s.end_time, s.created_by, s.created_at
  from public.shifts s where s.id not in (select id from mbt.shifts_before) order by s.created_at;
-- ② 既有排班被改到的（原欄位和快照不同的）——應該是 0 筆；不是 0 就不能直接清理
select '既有被改' 類別, b.id, b.emp_id, b.date, b.start_time||'→'||s.start_time 開始, b.end_time||'→'||s.end_time 結束
  from mbt.shifts_before b join public.shifts s using(id)
 where (s.emp_id,s.date,s.start_time,s.end_time,s.hours,s.note,s.leave_type,s.leave_hours,s.created_by,s.created_at)
   is distinct from (b.emp_id,b.date,b.start_time,b.end_time,b.hours,b.note,b.leave_type,b.leave_hours,b.created_by,b.created_at);
-- ③ 既有排班被刪掉的——應該是 0 筆
select '既有被刪' 類別, b.id, b.emp_id, b.date from mbt.shifts_before b where b.id not in (select id from public.shifts);
-- ④ 會還原的帳號欄位與會拿掉的東西
select 'e_coach.is_manager 會改回' 項目, (select is_manager::text from mbt.employee_before) 值
union all select 'duty_slots 會整張拿掉，現有筆數', (select count(*)::text from public.duty_slots)
union all select 'shifts 三欄會拿掉，本輪寫了值的筆數', (select count(*)::text from public.shifts where code is not null or is_sub is not null or sub_name is not null);
