/* 假資料（全部 zz 開頭），對應六項驗收 */
insert into employees values
 ('zz-adm','00000000-0000-0000-0000-00000000000a','業主','admin',false,'active'),
 ('zz-mgr','00000000-0000-0000-0000-00000000000b','店長A','coach',true,'active'),
 ('zz-mgr2','00000000-0000-0000-0000-00000000000c','店長B','coach',true,'active'),
 ('zz-fd','00000000-0000-0000-0000-00000000000d','櫃檯','front_desk',false,'active'),
 ('zz-coach','00000000-0000-0000-0000-00000000000e','教練','coach',false,'active'),
 ('zz-old','00000000-0000-0000-0000-00000000000f','舊店長','coach',true,'active');
insert into members values ('zzm1','王小明'),('zzm2','陳小華'),('zzm3','林小美');
insert into ticket_types values ('zz-tt-pt','教練課','私人教練'),('zz-tt-grp','團課','小班肌力'),('zz-tt-self','自主訓練','自主訓練'),('zz-tt-mas','按摩','運動按摩');
insert into bookings values
 ('zzb-ok1','zzm2','2027-01-03','checked_in',true,false,'2027-01-03 10:00+08'),
 ('zzb-ok2','zzm2','2027-01-04','completed',true,false,'2027-01-04 10:00+08'),
 ('zzb-ok3','zzm3','2027-01-04','checked_in',true,false,'2027-01-04 11:00+08'),
 ('zzb-booked','zzm3','2027-01-04','booked',false,null,null),
 ('zzb-noshow','zzm3','2027-01-05','no_show',false,true,null);
insert into member_tickets(id,member_id,ticket_type_id,plan_name,source,source_type,source_booking_id,start_date,expire_date,sessions_total,sessions_remaining,status) values
 -- 邊界（店休 A：2027-01-10～01-13）
 ('zzt-end-on-start','zzm1','zz-tt-pt','教練課 10 堂','purchase',null,null,'2026-07-01','2027-01-10',10,3,'usable'),
 ('zzt-end-before','zzm1','zz-tt-pt','教練課 10 堂','purchase',null,null,'2026-07-01','2027-01-09',10,3,'usable'),
 ('zzt-start-on-end','zzm1','zz-tt-grp','團課 8 堂','purchase',null,null,'2027-01-13','2027-02-28',8,8,'usable'),
 ('zzt-start-after','zzm1','zz-tt-grp','團課 8 堂','purchase',null,null,'2027-01-14','2027-03-01',8,8,'usable'),
 ('zzt-norem','zzm1','zz-tt-pt','教練課 10 堂','purchase',null,null,'2026-07-01','2027-02-01',10,0,'used_up'),
 ('zzt-refund','zzm1','zz-tt-pt','教練課 10 堂','purchase',null,null,'2026-07-01','2027-02-01',10,5,'refunded'),
 -- 第二場因第一場才符合（店休 B：2027-01-18）
 ('zzt-chain','zzm1','zz-tt-pt','教練課 5 堂','purchase',null,null,'2026-10-01','2027-01-11',5,2,'usable'),
 -- 同人兩批贈點分開延
 ('zzs-b1','zzm2','zz-tt-self','自主訓練點數','checkin_grant','checkin','zzb-ok1','2027-01-03','2027-01-10',2,2,'usable'),
 ('zzs-b2','zzm2','zz-tt-self','自主訓練點數','checkin_grant','checkin','zzb-ok2','2027-01-04','2027-01-11',2,1,'usable'),
 -- 只預約未到場、未到場、回收、購買點數、來源不明
 ('zzs-booked','zzm3','zz-tt-self','自主訓練點數','checkin_grant','checkin','zzb-booked','2027-01-04','2027-01-11',2,2,'usable'),
 ('zzs-noshow','zzm3','zz-tt-self','自主訓練點數','checkin_grant','checkin','zzb-noshow','2027-01-05','2027-01-12',2,2,'usable'),
 ('zzs-revoked','zzm3','zz-tt-self','自主訓練點數','checkin_grant','checkin_revoked','zzb-ok1','2027-01-03','2027-01-10',2,2,'expired'),
 ('zzs-bought','zzm3','zz-tt-self','自主訓練 10 點','purchase',null,null,'2026-12-01','2027-06-01',10,10,'usable'),
 ('zzs-legacy','zzm3','zz-tt-self','自主訓練點數','checkin_grant',null,'zzb-ok1','2027-01-03','2027-01-10',2,2,'usable'),
 -- Dot 複驗後的白名單：按摩、補課券、已過期狀態、沒有發點帳 → 待核對
 ('zzt-massage','zzm1','zz-tt-mas','按摩 5 次','purchase',null,null,'2026-10-01','2027-02-01',5,5,'usable'),
 ('zzt-makeup','zzm1','zz-tt-grp','團課補課券','makeup',null,null,'2026-12-01','2027-01-12',1,1,'usable'),
 ('zzt-expired','zzm1','zz-tt-pt','教練課 10 堂','purchase',null,null,'2026-07-01','2027-01-11',10,2,'expired'),
 ('zzs-nolog','zzm3','zz-tt-self','自主訓練點數','checkin_grant','checkin','zzb-ok3','2027-01-04','2027-01-11',2,2,'usable');
-- 共用防重：1/11 已被臨時停課延過的票（店休 A 涵蓋 1/11 → 不再延）；舊的 10/23 停課不影響
insert into member_tickets(id,member_id,ticket_type_id,plan_name,source,start_date,expire_date,sessions_total,sessions_remaining,status) values
 ('zzt-emerg-done','zzm1','zz-tt-pt','教練課 8 堂','purchase','2026-09-01','2027-01-20',8,4,'usable');
insert into ticket_logs(id,ticket_id,action,delta,operator,note) values
 ('zzl-e1','zzt-emerg-done','adjust',0,'店長','臨時停課展延：2027-01-13 → 2027-01-20（7 天）｜2027-01-11 全館停課　颱風停課'),
 ('zzl-e2','zzt-end-on-start','adjust',0,'店長','天災停課展延：2026-10-30 → 2026-11-06（7 天）｜2026-10-23 全館停課');
insert into ticket_logs(id,ticket_id,action,delta,operator,note) values
 ('zzl-1','zzs-b1','grant',2,'櫃檯','簽到贈點'),('zzl-2','zzs-b2','grant',2,'櫃檯','簽到贈點'),
 ('zzl-3','zzs-booked','grant',2,'櫃檯','簽到贈點'),('zzl-4','zzs-noshow','grant',2,'櫃檯','簽到贈點');
create table zz_snap as select id, sessions_total, sessions_remaining from member_tickets;
