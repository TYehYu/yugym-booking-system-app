-- 連線 A：櫃檯新增（帶櫃檯帳號的登入身分呼叫 fn_create_booking，跟前端同一支），指定訓練架 3。
-- 拿到結果後交易再開著 20 秒才提交，讓兩邊的交易確實重疊。整段一次按「Run」。
begin;
select set_config('request.jwt.claim.sub',(select auth_id::text from employees where id='e_fd'),true),
       set_config('request.jwt.claims',jsonb_build_object('sub',(select auth_id from employees where id='e_fd'),'role','authenticated')::text,true);
insert into public._vwh_race_log(conn,pid,call_start) values ('A 櫃檯',pg_backend_pid(),clock_timestamp());
update public._vwh_race_log set result=fn_create_booking('m19f9471f2d33536','zz-draft-gate-target-20261201','私人教練','coaching_session','2027-01-14','16:00',60,
                         'general','general_area',null,'TEST-PT10','zzr-desk-'||txid_current(),'multi_3') where conn='A 櫃檯';
update public._vwh_race_log set call_end=clock_timestamp() where conn='A 櫃檯';
select pg_sleep(20);
commit;
update public._vwh_race_log set committed=clock_timestamp() where conn='A 櫃檯';
select conn as 連線, result as 回傳 from public._vwh_race_log where conn='A 櫃檯';
