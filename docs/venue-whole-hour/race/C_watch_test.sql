-- 連線 C（可選）：A、B 都送出後馬上跑，看到其中一條在等另一條的鎖＝兩個交易真的重疊。
select pid, wait_event_type, wait_event, state, now()-xact_start as 交易已開, left(query,60) as 查詢
  from pg_stat_activity where query ilike '%fn_create_booking%' or query ilike '%fn_member_self_book%';
select l.pid, l.locktype, l.granted from pg_locks l where l.locktype='advisory';
