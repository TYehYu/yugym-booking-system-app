-- 清理（只在測試專案）：只刪「2 的清單裡、核對過的那幾個 id」，不用條件猜。
-- ⚠ 未執行。跑之前把 2 ① 核對過的 id 一個一個填進下面 v_ids，其他什麼都不刪。
begin;
do $$
declare
  v_ids text[] := array[]::text[];   -- ← 填入核對過的本輪排班 id，例如 array['shift_xxx','shift_yyy']
  v_n int;
begin
  if to_regnamespace('mbt') is null then raise exception '停止：沒有 mbt 快照（不是裝過點驗的測試專案）'; end if;
  -- 本輪不可以有「特休」排班：特休會連動特休帳戶（觸發器 fn_leave_shift_apply），刪掉不保證帳戶回到原狀
  if exists(select 1 from public.shifts where id = any(v_ids) and leave_type='特休') then raise exception '停止：清單裡有特休，要人工處理'; end if;
  -- 清單裡每一個都必須是本輪新增（快照裡沒有）
  if exists(select 1 from unnest(v_ids) i where i in (select id from mbt.shifts_before)) then raise exception '停止：清單裡有既有排班'; end if;
  -- 既有排班有被改或被刪就停，交給人判斷（不自動覆寫）
  if exists(select 1 from mbt.shifts_before b where b.id not in (select id from public.shifts)) then raise exception '停止：有既有排班被刪'; end if;
  if exists(select 1 from mbt.shifts_before b join public.shifts s using(id)
     where (s.emp_id,s.date,s.start_time,s.end_time,s.hours,s.note,s.leave_type,s.leave_hours,s.created_by,s.created_at)
       is distinct from (b.emp_id,b.date,b.start_time,b.end_time,b.hours,b.note,b.leave_type,b.leave_hours,b.created_by,b.created_at))
     then raise exception '停止：有既有排班被改'; end if;
  delete from public.shifts where id = any(v_ids);
  get diagnostics v_n = row_count;
  if v_n <> coalesce(array_length(v_ids,1),0) then raise exception '停止：刪到的筆數 % 和清單 % 不同', v_n, coalesce(array_length(v_ids,1),0); end if;
  -- 清單以外還有本輪新增的就停（代表清單漏了，或有別人在測）
  if exists(select 1 from public.shifts where id not in (select id from mbt.shifts_before)) then raise exception '停止：還有清單以外的新排班'; end if;
end $$;
-- 帳號整列還原成快照的 is_manager
update public.employees e set is_manager=b.is_manager from mbt.employee_before b where e.id=b.id;
drop table public.duty_slots;
alter table public.shifts drop column code, drop column is_sub, drop column sub_name;
-- 前後核對：排班筆數、整表核對值、e_coach 整列都要和快照一模一樣，否則整個交易退回
do $$ begin
  if (select count(*) from public.shifts) <> (select shifts_count from mbt.meta) then raise exception '核對失敗：排班筆數不同'; end if;
  if (select md5(coalesce(string_agg(t::text,'|' order by t.id),'')) from public.shifts t) <> (select shifts_md5 from mbt.meta) then raise exception '核對失敗：排班內容不同'; end if;
  if (select md5((to_jsonb(t)-'updated_at')::text) from public.employees t where id='e_coach') <> (select e_coach_md5 from mbt.meta) then raise exception '核對失敗：e_coach 不同'; end if;
end $$;
drop schema mbt cascade;
commit;
