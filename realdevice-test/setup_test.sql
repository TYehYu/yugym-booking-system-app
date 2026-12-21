-- 只給測試庫：PR #7 真機點驗的假資料（2026-12-29 週二）。會提交、留著給真機點；點驗完跑 cleanup_test.sql。
-- 占位課的教練是「管理員A」(e_admin)；點驗時櫃檯請排「教練C」(e_coach)、會員用「一般會員」(m_reg)。
do $t$
begin
  if (select md5(system_identifier::text) from pg_control_system())<>'dd3f15b319b142c234259b5746560bc2' then raise exception 'TEST_ONLY'; end if;
  if exists (select 1 from bookings where date='2026-12-29') then raise exception '2026-12-29 已有資料，先跑 cleanup_test.sql'; end if;
  create table if not exists public._vwh_rd_state(k text primary key, v jsonb, at timestamptz default now());
  revoke all on public._vwh_rd_state from anon, authenticated;
  insert into public._vwh_rd_state(k,v) values
    ('tk_self',  (select to_jsonb(t) from member_tickets t where id='TK-19f7aa9231bf8ff')),
    ('tk_pt',    (select to_jsonb(t) from member_tickets t where id='TK-mrudybzs5af0')),
    ('venues_added', (select coalesce(to_jsonb(array_agg(x)),'[]'::jsonb) from unnest(array['multi','group']) x where not exists (select 1 from venues where id=x))),
    ('logs_before', (select to_jsonb(count(*)) from ticket_logs where ticket_id in ('TK-19f7aa9231bf8ff','TK-mrudybzs5af0')))
  on conflict (k) do nothing;
  -- 場地表照正式庫（測試庫原本只有跑步機）
  insert into venues(id,name,capacity,categories,active,sort_order) values
    ('multi','史密斯訓練架',3,'["私人教練","體驗"]'::jsonb,true,1),
    ('group','團課教室',1,'["小班肌力"]'::jsonb,true,3)
  on conflict (id) do nothing;
  -- 會員自主訓練票：效期延到點驗日之後、堂數設 5（清理時放回原值）
  update member_tickets set expire_date='2027-01-31', sessions_remaining=5 where id='TK-19f7aa9231bf8ff';
  insert into bookings(id,member_id,coach_id,category,date,start_time,duration,status,venue_unit,note,created_at) values
    -- 11:00：訓練架 1、2 有課、訓練架 3 從 10:30 有課（只空半小時）→ 教練課要改配團課教室；自主訓練一樣
    ('zzrd-1100-m1',null,'e_admin','私人教練','2026-12-29','11:00',60,'booked','multi_1','真機點驗占位',now()),
    ('zzrd-1100-m2',null,'e_admin','私人教練','2026-12-29','11:00',60,'booked','multi_2','真機點驗占位',now()),
    ('zzrd-1030-m3',null,'e_admin','私人教練','2026-12-29','10:30',60,'booked','multi_3','真機點驗占位',now()),
    -- 14:00：訓練架 1、2、3（3 從 13:30）、團課教室、跑步機 1、2 都有人 → 額滿
    ('zzrd-1400-m1',null,'e_admin','私人教練','2026-12-29','14:00',60,'booked','multi_1','真機點驗占位',now()),
    ('zzrd-1400-m2',null,'e_admin','私人教練','2026-12-29','14:00',60,'booked','multi_2','真機點驗占位',now()),
    ('zzrd-1330-m3',null,'e_admin','私人教練','2026-12-29','13:30',60,'booked','multi_3','真機點驗占位',now()),
    ('zzrd-1400-g1',null,'e_admin','小班肌力','2026-12-29','14:00',60,'booked','group_1','真機點驗占位',now()),
    ('zzrd-1400-t1',null,'e_admin','自主訓練','2026-12-29','14:00',60,'booked','treadmill_1','真機點驗占位',now()),
    ('zzrd-1400-t2',null,'e_admin','自主訓練','2026-12-29','14:00',60,'booked','treadmill_2','真機點驗占位',now()),
    -- 16:30：訓練架 1 有課（16:30～17:30）→ 改期／拖曳／換場地到 17:00 訓練架 1 會撞
    ('zzrd-1630-m1',null,'e_admin','私人教練','2026-12-29','16:30',60,'booked','multi_1','真機點驗占位',now()),
    -- 12:30（新舊版差在這裡）：訓練架 1、3 12:00～13:00、訓練架 2 13:00～14:00。每半小時只有 2 台在用，
    -- 但沒有一台 12:30～13:30 整段空著：舊版會給訓練架 3（跟 12:00 那堂重疊半小時），新版改配團課教室。
    ('zzrd-1200-m1',null,'e_admin','私人教練','2026-12-29','12:00',60,'booked','multi_1','真機點驗占位',now()),
    ('zzrd-1200-m3',null,'e_admin','私人教練','2026-12-29','12:00',60,'booked','multi_3','真機點驗占位',now()),
    ('zzrd-1300-m2',null,'e_admin','私人教練','2026-12-29','13:00',60,'booked','multi_2','真機點驗占位',now());
  -- 舊課沒台號（上線前的資料）：關掉觸發器才放得進去
  alter table bookings disable trigger trg_bookings_venue_whole_hour;
  insert into bookings(id,member_id,coach_id,category,date,start_time,duration,status,venue_unit,note,created_at) values
    ('zzrd-old-1800','m_reg','e_coach','私人教練','2026-12-29','18:00',60,'booked',null,'舊課沒台號（真機點驗）',now());
  alter table bookings enable trigger trg_bookings_venue_whole_hour;
end $t$;
