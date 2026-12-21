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
