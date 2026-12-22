-- 獨立測試專案的假資料（全部 zz- 開頭、全部虛構）。⚠ 未執行；新專案建好、結構複製完、核准後才跑。
-- 環境識別：只在「沒有任何員工、也沒有任何會員」的新專案跑；正式庫與共用測試專案都有資料，會在這裡停下。
begin;
do $$ begin
  if exists(select 1 from public.employees) or exists(select 1 from public.members) then
    raise exception '停止：這個資料庫已經有員工或會員，不是全新的獨立測試專案';
  end if;
end $$;

insert into public.venues(id,name,capacity,categories,active,sort_order) values
 ('multi','史密斯訓練架',3,'["私人教練","體驗"]',true,1),
 ('group','團課教室',1,'["小班肌力"]',true,2),
 ('treadmill','跑步機',2,'["自主訓練"]',true,3);

insert into public.ticket_types(id,name,category,active,sellable,sort_order) values
 ('zz-tt-pt','測試教練課','私人教練',true,true,1);

insert into public.employees(id,name,nickname,role,employment_type,is_manager,status,need_duty,need_punch,can_teach,job_title,duty_order) values
 ('zz-e-admin','測試管理員','ADMIN','admin','full_time',false,'active',false,false,true,'負責人',1),
 ('zz-e-mgr','測試主管','MGR','coach','full_time',true,'active',true,true,true,'主管',2),
 ('zz-e-c1','測試教練甲','C1','coach','full_time',false,'active',true,true,true,'教練',3),
 ('zz-e-c2','測試教練乙','C2','coach','part_time',false,'active',true,true,true,'教練',4),
 ('zz-e-desk','測試櫃檯','DESK','front_desk','part_time',false,'active',false,true,false,'櫃檯',5);

insert into public.members(id,name,phone,status,default_coach_id,is_pt) values
 ('zz-m-1','測試會員','0900000001','active','zz-e-c1',true),
 ('zz-m-2','測試會員二','0900000002','active','zz-e-c2',true);   -- 不建帳號；只用來確認別人看不到他

insert into public.member_tickets(id,member_id,ticket_type_id,plan_name,format,purchase_date,start_date,expire_date,sessions_total,sessions_remaining,status)
values ('zz-tk-1','zz-m-1','zz-tt-pt','測試教練課 12 堂','1V1',current_date-14,current_date-14,current_date+180,12,8,'usable'),
       ('zz-tk-2','zz-m-2','zz-tt-pt','測試教練課 12 堂','1V1',current_date-14,current_date-14,current_date+180,12,11,'usable');
-- 剩餘堂數＝總堂數－已預約的堂數：現行規則是「預約時扣 1 堂」，所以下面每一筆有票的預約都配一筆 deduct 帳（−1）。
-- 若少了這筆帳，櫃檯取消時會判成「這一堂沒有扣過票、不退」，驗收期待就會錯。

-- 本週（週一到週日）每天：主管晚班、教練甲早班；教練乙只排週三、週五；週六日不排，留給主管點驗「新增」
insert into public.shifts(id,emp_id,date,start_time,end_time,hours,created_by)
select 'zz-sh-'||e.id||'-'||d::date, e.id, d::date, e.st, e.en, e.h, 'zz-e-admin'
  from generate_series(date_trunc('week',current_date), date_trunc('week',current_date)+interval '4 days', interval '1 day') d
  cross join (values ('zz-e-mgr','17:00','21:00',4),('zz-e-c1','09:00','13:00',4)) e(id,st,en,h);
insert into public.shifts(id,emp_id,date,start_time,end_time,hours,created_by)
select 'zz-sh-zz-e-c2-'||d::date,'zz-e-c2',d::date,'13:00','17:00',4,'zz-e-admin'
  from (values (date_trunc('week',current_date)+interval '2 days'),(date_trunc('week',current_date)+interval '4 days')) v(d);

-- 每週固定值班（週一到週五，早班教練甲、晚班主管；id 格式照前端 DS-W{星期}-{時段}）
insert into public.duty_slots(id,weekday,date,segment,coach_ids,updated_by)
select 'DS-W'||w||'-'||s.seg, w, null, s.seg, s.ids::jsonb, 'zz-e-admin'
  from generate_series(1,5) w cross join (values ('am','["zz-e-c1"]'),('eve','["zz-e-mgr"]')) s(seg,ids);

-- 本週的課：教練甲兩堂、教練乙一堂、主管一堂（給主管看別人的課）；教練乙另一堂是測試會員二的（確認會員一與教練甲看不到他的資料）
insert into public.bookings(id,member_id,coach_id,ticket_id,ticket_type_id,category,format,date,start_time,duration,status,venue_unit,created_by)
values
 ('zz-bk-1','zz-m-1','zz-e-c1','zz-tk-1','zz-tt-pt','私人教練','1V1',current_date,'10:00',60,'booked','multi_1','zz-e-admin'),
 ('zz-bk-2','zz-m-1','zz-e-c1','zz-tk-1','zz-tt-pt','私人教練','1V1',current_date+1,'11:00',60,'booked','multi_2','zz-e-admin'),
 ('zz-bk-3','zz-m-1','zz-e-c2','zz-tk-1','zz-tt-pt','私人教練','1V1',current_date+2,'14:00',60,'booked','multi_1','zz-e-admin'),
 ('zz-bk-4','zz-m-1','zz-e-mgr','zz-tk-1','zz-tt-pt','私人教練','1V1',current_date,'18:00',60,'booked','multi_3','zz-e-admin'),
 ('zz-bk-5','zz-m-2','zz-e-c2','zz-tk-2','zz-tt-pt','私人教練','1V1',current_date+3,'15:00',60,'booked','multi_2','zz-e-admin');

insert into public.ticket_logs(id,ticket_id,action,delta,booking_id,operator,note,created_at)
select 'zz-lg-'||b.id, b.ticket_id, 'deduct', -1, b.id, 'zz-e-admin', '預約扣課（假資料）', now()
  from public.bookings b where b.id like 'zz-bk-%';

commit;
