/* 假資料（全部 zz 開頭），對應六項驗收 */
insert into employees values
 ('zz-adm','00000000-0000-0000-0000-00000000000a','業主','admin',false,'active'),
 ('zz-mgr','00000000-0000-0000-0000-00000000000b','店長A','coach',true,'active'),
 ('zz-mgr2','00000000-0000-0000-0000-00000000000c','店長B','coach',true,'active'),
 ('zz-fd','00000000-0000-0000-0000-00000000000d','櫃檯','front_desk',false,'active'),
 ('zz-coach','00000000-0000-0000-0000-00000000000e','教練','coach',false,'active'),
 ('zz-old','00000000-0000-0000-0000-00000000000f','舊店長','coach',true,'active');
insert into members values ('zzm1','王小明'),('zzm2','陳小華'),('zzm3','林小美');
insert into ticket_types values ('zz-tt-pt','教練課','私人教練'),('zz-tt-grp','團課','小班肌力'),('zz-tt-self','自主訓練','自主訓練');
insert into bookings values
 ('zzb-ok1','zzm2','2027-01-03','checked_in',true,false),
 ('zzb-ok2','zzm2','2027-01-04','completed',true,false),
 ('zzb-booked','zzm3','2027-01-04','booked',false,null),
 ('zzb-noshow','zzm3','2027-01-05','no_show',false,true);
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
 ('zzs-legacy','zzm3','zz-tt-self','自主訓練點數','checkin_grant',null,'zzb-ok1','2027-01-03','2027-01-10',2,2,'usable');
create table zz_snap as select id, sessions_total, sessions_remaining from member_tickets;
