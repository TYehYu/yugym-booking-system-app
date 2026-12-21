-- 只給測試庫（yugym-sprint3-test）。兩條獨立連線搶最後一台：先跑這支一次（會提交，留下假資料，9_cleanup_test.sql 會清掉）。
-- 前提：已套 ../sync_round3_test.sql。
-- 2027-01-14 16:00：訓練架 1、2 已有人，只剩訓練架 3。不提供替代場地：兩邊都指定 multi_3。
do $t$
begin
  if (select md5(system_identifier::text) from pg_control_system())<>'dd3f15b319b142c234259b5746560bc2' then raise exception 'TEST_ONLY'; end if;
  if exists (select 1 from bookings where date='2027-01-14') then raise exception '2027-01-14 已有資料，先跑 9_cleanup_test.sql'; end if;
  create table if not exists public._vwh_race_state(k text primary key, v jsonb);
  revoke all on public._vwh_race_state from anon, authenticated;
  -- 兩邊各自把時間與回傳記在這裡（SQL Editor 只顯示最後一段結果，所以記下來最後一起看）
  create table if not exists public._vwh_race_log(conn text primary key, pid int, call_start timestamptz, result jsonb, call_end timestamptz, committed timestamptz);
  revoke all on public._vwh_race_log from anon, authenticated;
  delete from public._vwh_race_log;
  insert into public._vwh_race_state values
    ('tk_member', (select to_jsonb(t) from member_tickets t where id='TK-19f7aa9231bf8ff')),
    ('tk_pt',     (select to_jsonb(t) from member_tickets t where id='TEST-PT10')),
    ('venues_added', (select to_jsonb(array_agg(x)) from unnest(array['multi','group']) x where not exists (select 1 from venues where id=x)))
  on conflict (k) do nothing;
  insert into venues(id,name,capacity,categories,active,sort_order) values
    ('multi','史密斯訓練架',3,'["私人教練","體驗"]'::jsonb,true,1),
    ('group','團課教室',1,'["小班肌力"]'::jsonb,true,3)
  on conflict (id) do nothing;
  update member_tickets set expire_date='2027-12-31' where id='TK-19f7aa9231bf8ff';   -- 效期延到測試日之後；堂數不動
  insert into bookings(id,coach_id,category,date,start_time,duration,status,venue_unit,created_at) values
    ('zzr-1','e_coach','私人教練','2027-01-14','16:00',60,'booked','multi_1',now()),
    ('zzr-2','e_coach','私人教練','2027-01-14','16:00',60,'booked','multi_2',now());
end $t$;
