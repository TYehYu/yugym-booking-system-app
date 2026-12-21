-- 連線 B：會員自助預約（帶會員的登入身分呼叫 fn_member_self_book，跟手機端同一支），指定訓練架 3。
-- 拿到結果後交易再開著 20 秒才提交。整段一次按「Run」。
begin;
select set_config('request.jwt.claim.sub',(select auth_id::text from members where id='m_reg'),true),
       set_config('request.jwt.claims',jsonb_build_object('sub',(select auth_id from members where id='m_reg'),'role','authenticated')::text,true);
insert into public._vwh_race_log(conn,pid,call_start) values ('B 會員',pg_backend_pid(),clock_timestamp());
update public._vwh_race_log set result=fn_member_self_book('2027-01-14','16:00','TK-19f7aa9231bf8ff','multi_3',null,1) where conn='B 會員';
update public._vwh_race_log set call_end=clock_timestamp() where conn='B 會員';
select pg_sleep(20);
commit;
update public._vwh_race_log set committed=clock_timestamp() where conn='B 會員';
select conn as 連線, result as 回傳 from public._vwh_race_log where conn='B 會員';
