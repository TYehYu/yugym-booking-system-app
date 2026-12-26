#!/bin/bash
# 兩位主管同時按確認：第一位還沒送出（交易未結束）時第二位也按，第二位要等，之後回「已完成」，票只延一次。
H=$1; P=$2; U=$3; DB=$4
q(){ psql -h $H -p $P -U $U -d $DB -qAt "$@"; }
q -c "drop database if exists x" >/dev/null 2>&1
q <<'SQL' >/dev/null
select set_config('test.uid',(select auth_id::text from employees where id='zz-mgr'),false);
update closure_periods set status='cancelled' where status='scheduled';
insert into member_tickets(id,member_id,ticket_type_id,plan_name,start_date,expire_date,sessions_total,sessions_remaining)
 values ('zzt-race','zzm1','zz-tt-pt','併發票','2026-12-01','2027-02-10',5,5);
select fn_closure_save(null,'planned','併發測試','2027-02-05','2027-02-06');
SQL
CID=$(q -c "select id from closure_periods where title='併發測試'")
HASH=$(q -c "select set_config('test.uid',(select auth_id::text from employees where id='zz-mgr'),false); select fn_closure_preview('$CID')->>'hash'" | tail -1)
( q <<SQL
select set_config('test.uid',(select auth_id::text from employees where id='zz-mgr'),false);
begin; select fn_closure_confirm('$CID','$HASH',gen_random_uuid())->>'already'; select pg_sleep(2); commit;
SQL
) > /tmp/cl_r1 &
sleep 0.7
R2=$(q <<SQL | tail -1
select set_config('test.uid',(select auth_id::text from employees where id='zz-mgr2'),false);
select fn_closure_confirm('$CID','$HASH',gen_random_uuid())->>'already';
SQL
)
wait
R1=$(grep -E '^(true|false)$' /tmp/cl_r1 | head -1)
E=$(q -c "select expire_date from member_tickets where id='zzt-race'")
N=$(q -c "select count(*) from closure_extensions where closure_id='$CID' and ticket_id='zzt-race'")
if [ "$R1" = "false" ] && [ "$R2" = "true" ] && [ "$E" = "2027-02-17" ] && [ "$N" = "1" ]; then
  echo "PASS 兩人同時確認：第二位等第一位完成後回「已完成」，票只延一次（2/10→2/17）"
else echo "FAIL 併發 r1=$R1 r2=$R2 expire=$E n=$N"; exit 1; fi

# Dot 第二次複驗：確認與寫入之間，另一台把最後一點用掉 → 確認要停，什麼都不寫。
# 另一台先開交易把點數扣到 0（還沒送出），這時主管按確認（hash 還是舊的、會等鎖），另一台送出後，確認要回 STALE。
q <<'SQL' >/dev/null
select set_config('test.uid',(select auth_id::text from employees where id='zz-mgr'),false);
update closure_periods set status='cancelled' where status='scheduled';
insert into member_tickets(id,member_id,ticket_type_id,plan_name,source,source_type,source_booking_id,start_date,expire_date,sessions_total,sessions_remaining)
 values ('zzs-last','zzm2','zz-tt-self','自主訓練點數','checkin_grant','checkin','zzb-ok1','2027-03-01','2027-03-12',2,1);
insert into ticket_logs(id,ticket_id,action,delta,operator,note) values ('zzl-last','zzs-last','grant',2,'櫃檯','簽到贈點');
select fn_closure_save(null,'planned','最後一點測試','2027-03-10','2027-03-11');
SQL
CID2=$(q -c "select id from closure_periods where title='最後一點測試'")
HASH2=$(q -c "select set_config('test.uid',(select auth_id::text from employees where id='zz-mgr'),false); select fn_closure_preview('$CID2')->>'hash'" | tail -1)
( q <<'SQL'
begin; update member_tickets set sessions_remaining=0 where id='zzs-last'; select pg_sleep(2); commit;
SQL
) >/dev/null &
sleep 0.7
R3=$(q 2>&1 <<SQL | grep -m1 -E "ERROR|^(true|false)$"
select set_config('test.uid',(select auth_id::text from employees where id='zz-mgr'),false);
select fn_closure_confirm('$CID2','$HASH2',gen_random_uuid())->>'ok';
SQL
)
wait
E2=$(q -c "select expire_date from member_tickets where id='zzs-last'")
N2=$(q -c "select count(*) from closure_extensions where closure_id='$CID2'")
S2=$(q -c "select status from closure_periods where id='$CID2'")
if echo "$R3" | grep -q "CLOSURE.STALE" && [ "$E2" = "2027-03-12" ] && [ "$N2" = "0" ] && [ "$S2" = "scheduled" ]; then
  echo "PASS 確認與寫入之間另一台用掉最後一點：確認停下（STALE），沒有延、沒有記錄、這一場仍是未展延"
else echo "FAIL 最後一點 r=$R3 expire=$E2 n=$N2 status=$S2"; exit 1; fi
# 同一場重新預覽後確認：用完的那批不在名單裡
HASH3=$(q -c "select set_config('test.uid',(select auth_id::text from employees where id='zz-mgr'),false); select fn_closure_preview('$CID2')->>'hash'" | tail -1)
q -c "select set_config('test.uid',(select auth_id::text from employees where id='zz-mgr'),false); select fn_closure_confirm('$CID2','$HASH3',gen_random_uuid())" >/dev/null
E3=$(q -c "select expire_date from member_tickets where id='zzs-last'")
[ "$E3" = "2027-03-12" ] && echo "PASS 重新預覽再確認：用完的那批不延" || { echo "FAIL 重新確認 expire=$E3"; exit 1; }

# Dot 第三次複驗：兩個主管同時新增重疊店休 → 只能成一場，另一位回「日期重疊」。
q <<'SQL' >/dev/null
update closure_periods set status='cancelled' where status='scheduled';
SQL
( q <<'SQL'
select set_config('test.uid',(select auth_id::text from employees where id='zz-mgr'),false);
begin; select fn_closure_save(null,'planned','主管A的春節','2027-02-14','2027-02-17')->>'ok'; select pg_sleep(2); commit;
SQL
) > /tmp/cl_o1 2>&1 &
sleep 0.7
O2=$(q 2>&1 <<'SQL' | grep -m1 -E "ERROR|^(true|false)$"
select set_config('test.uid',(select auth_id::text from employees where id='zz-mgr2'),false);
select fn_closure_save(null,'planned','主管B的春節','2027-02-16','2027-02-20')->>'ok';
SQL
)
wait
NO=$(q -c "select count(*) from closure_periods where status<>'cancelled' and daterange(start_date,end_date,'[]') && daterange('2027-02-14','2027-02-20','[]')")
if echo "$O2" | grep -q "CLOSURE.OVERLAP" && [ "$NO" = "1" ]; then
  echo "PASS 兩個主管同時新增重疊店休：只成一場，另一位回日期重疊"
else echo "FAIL 重疊 o2=$O2 n=$NO"; exit 1; fi

# Dot 第四次複驗：同時送出也不會重延 —— 兩台同時按臨時停課展延；臨時停課和店休確認同時送出。
q <<'SQL' >/dev/null
update closure_periods set status='cancelled' where status='scheduled';
insert into member_tickets(id,member_id,ticket_type_id,plan_name,start_date,expire_date,sessions_total,sessions_remaining)
 values ('zzr-1','zzm1','zz-tt-pt','併發臨時停課','2026-12-01','2027-05-20',5,5),('zzr-2','zzm1','zz-tt-pt','臨停對店休','2026-12-01','2027-06-20',5,5);
insert into bookings(id,member_id,date,status,ticket_id,cancel_reason) values
 ('zzrb-1','zzm1','2027-05-01','cancelled','zzr-1','臨時停課・颱風'),('zzrb-2','zzm1','2027-06-10','cancelled','zzr-2','臨時停課・颱風');
SQL
MGR="select set_config('test.uid',(select auth_id::text from employees where id='zz-mgr'),false);"
MGR2="select set_config('test.uid',(select auth_id::text from employees where id='zz-mgr2'),false);"
( q -c "$MGR begin; select fn_cday_extend('2027-05-01', array['zzr-1'], 7, '颱風'); select pg_sleep(2); commit;" ) >/dev/null 2>&1 &
sleep 0.7
C2=$(q -c "$MGR2 select fn_cday_extend('2027-05-01', array['zzr-1'], 7, '颱風')->>'skipped'" | tail -1)
wait
E=$(q -c "select expire_date from member_tickets where id='zzr-1'")
if [ "$C2" = "1" ] && [ "$E" = "2027-05-27" ]; then echo "PASS 兩台同時按臨時停課展延：後到的等前一筆做完再跳過，只延一次（5/20→5/27）"
else echo "FAIL 臨停併發 c2=$C2 expire=$E"; exit 1; fi
q -c "$MGR select fn_closure_save(null,'planned','六月店休','2027-06-10','2027-06-11')" >/dev/null
CID4=$(q -c "select id from closure_periods where title='六月店休'")
H4=$(q -c "$MGR select fn_closure_preview('$CID4')->>'hash'" | tail -1)
( q -c "$MGR begin; select fn_cday_extend('2027-06-10', array['zzr-2'], 7, '颱風'); select pg_sleep(2); commit;" ) >/dev/null 2>&1 &
sleep 0.7
C3=$(q 2>&1 -c "$MGR2 select fn_closure_confirm('$CID4','$H4',gen_random_uuid())->>'ok'" | grep -m1 -E "ERROR|^(true|false)$")
wait
E4=$(q -c "select expire_date from member_tickets where id='zzr-2'")
S4=$(q -c "select status from closure_periods where id='$CID4'")
if echo "$C3" | grep -q "CLOSURE.STALE" && [ "$E4" = "2027-06-27" ] && [ "$S4" = "scheduled" ]; then
  echo "PASS 臨時停課與店休確認同時送出：店休那筆撞到同一列防重、整筆停下，票只延一次（6/20→6/27）"
else echo "FAIL 臨停對店休 c3=$C3 expire=$E4 status=$S4"; exit 1; fi

# Dot 第五次複驗：兩個入口的鎖定順序統一成「先鎖票（照 id 由小到大）、再佔防重」，驗兩種先後、兩邊各鎖到一半。
# 用第三個連線把其中一邊卡在半路，另一邊這時送出；舊順序在 ① 會互等（資料庫判死結、其中一筆被殺掉）。
q <<'SQL' >/dev/null
update closure_periods set status='cancelled' where status='scheduled';
insert into member_tickets(id,member_id,ticket_type_id,plan_name,start_date,expire_date,sessions_total,sessions_remaining) values
 ('zzr-0','zzm1','zz-tt-pt','店休先處理的票','2026-12-01','2027-07-15',5,5),
 ('zzr-3','zzm1','zz-tt-pt','店休先鎖一半','2026-12-01','2027-07-20',5,5),
 ('zzr-5','zzm1','zz-tt-pt','臨停先鎖一半A','2027-08-01','2027-08-20',5,5),
 ('zzr-6','zzm1','zz-tt-pt','臨停先鎖一半B','2027-08-01','2027-08-20',5,5);
insert into bookings(id,member_id,date,status,ticket_id,cancel_reason) values
 ('zzrb-3','zzm1','2027-07-10','cancelled','zzr-3','臨時停課・颱風'),
 ('zzrb-5','zzm1','2027-08-10','cancelled','zzr-5','臨時停課・颱風'),
 ('zzrb-6','zzm1','2027-08-10','cancelled','zzr-6','臨時停課・颱風');
SQL
# ① 店休先到：票已全部鎖住、正在佔防重時卡住（第三個連線先占住它前一張票 zzr-0 的防重那一列）；臨時停課這時送出 zzr-3
q -c "$MGR select fn_closure_save(null,'planned','七月店休','2027-07-10','2027-07-11')" >/dev/null
CID5=$(q -c "select id from closure_periods where title='七月店休'")
H5=$(q -c "$MGR select fn_closure_preview('$CID5')->>'hash'" | tail -1)
( q -c "begin; insert into closure_day_marks(ticket_id,day,source) values ('zzr-0','2027-07-10','planned'); select pg_sleep(3); rollback;" ) >/dev/null 2>&1 &
sleep 0.5
( q -c "$MGR select fn_closure_confirm('$CID5','$H5',gen_random_uuid())->>'ok'" > /tmp/cl_l1 2>&1 ) &
sleep 0.8
( q -c "$MGR2 select fn_cday_extend('2027-07-10', array['zzr-3'], 7, '颱風')::text" > /tmp/cl_l2 2>&1 ) &
wait
L1=$(grep -m1 -E "ERROR|^(true|false)$" /tmp/cl_l1); L2=$(grep -m1 -E "ERROR|^\{" /tmp/cl_l2)
E5=$(q -c "select expire_date from member_tickets where id='zzr-3'")
N5=$(q -c "select count(*) from ticket_logs where ticket_id='zzr-3'")
if [ "$L1" = "true" ] && echo "$L2" | grep -q '"skipped": 1' && [ "$E5" = "2027-07-27" ] && [ "$N5" = "1" ] && ! grep -qi deadlock /tmp/cl_l1 /tmp/cl_l2; then
  echo "PASS 店休先鎖到一半、臨時停課後到：臨時停課排在那張票前面，店休做完它再跳過；沒有互等，只延一次（7/20→7/27）"
else echo "FAIL 店休先鎖一半 l1=$L1 l2=$L2 expire=$E5 logs=$N5 $(grep -i deadlock /tmp/cl_l1 /tmp/cl_l2)"; exit 1; fi
# ② 臨時停課先到：已鎖住並延好 zzr-5、卡在 zzr-6（第三個連線先鎖住那張票）；店休確認這時送出
q -c "$MGR select fn_closure_save(null,'planned','八月店休','2027-08-10','2027-08-10')" >/dev/null
CID6=$(q -c "select id from closure_periods where title='八月店休'")
H6=$(q -c "$MGR select fn_closure_preview('$CID6')->>'hash'" | tail -1)
( q -c "begin; select 1 from member_tickets where id='zzr-6' for update; select pg_sleep(3); commit;" ) >/dev/null 2>&1 &
sleep 0.5
( q -c "$MGR2 select fn_cday_extend('2027-08-10', array['zzr-5','zzr-6'], 7, '颱風')::text" > /tmp/cl_l3 2>&1 ) &
sleep 0.8
( q -c "$MGR select fn_closure_confirm('$CID6','$H6',gen_random_uuid())->>'ok'" > /tmp/cl_l4 2>&1 ) &
wait
L3=$(grep -m1 -E "ERROR|^\{" /tmp/cl_l3); L4=$(grep -m1 -E "ERROR|^(true|false)$" /tmp/cl_l4)
E6=$(q -c "select string_agg(expire_date::text,',' order by id) from member_tickets where id in ('zzr-5','zzr-6')")
if echo "$L3" | grep -q '"extended": 2' && echo "$L4" | grep -q "CLOSURE.STALE" && [ "$E6" = "2027-08-27,2027-08-27" ] && ! grep -qi deadlock /tmp/cl_l3 /tmp/cl_l4; then
  echo "PASS 臨時停課先鎖到一半、店休後到：店休在第一張票前面排隊，等臨時停課做完再核對、名單變了就停下；沒有互等"
else echo "FAIL 臨停先鎖一半 l3=$L3 l4=$L4 expire=$E6 $(grep -i deadlock /tmp/cl_l3 /tmp/cl_l4)"; exit 1; fi
H7=$(q -c "$MGR select fn_closure_preview('$CID6')->>'hash'" | tail -1)
R7=$(q -c "$MGR select fn_closure_confirm('$CID6','$H7',gen_random_uuid())->>'ok'" | tail -1)
E7=$(q -c "select string_agg(expire_date::text,',' order by id) from member_tickets where id in ('zzr-5','zzr-6')")
if [ "$R7" = "true" ] && [ "$E7" = "2027-08-27,2027-08-27" ]; then echo "PASS 店休重新預覽後確認：那兩張列為已延過，不再延"
else echo "FAIL 重新確認 r7=$R7 expire=$E7"; exit 1; fi
