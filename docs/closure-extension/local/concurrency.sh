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
