-- 連線 B：會員自助預約（用 m_reg 的登入身分呼叫 fn_member_self_book，跟手機端同一支）。
begin;
select set_config('request.jwt.claim.sub',(select auth_id::text from members where id='m_reg'),true),
       set_config('request.jwt.claims',jsonb_build_object('sub',(select auth_id from members where id='m_reg'),'role','authenticated')::text,true);
set local role authenticated;
select 'B 會員' as 連線, pg_backend_pid() as pid, clock_timestamp() as 呼叫開始,
       fn_member_self_book('2027-01-14','16:00','TK-19f7aa9231bf8ff','multi_3',null,1) as 回傳,
       clock_timestamp() as 呼叫結束;
select pg_sleep(8);
commit;
select 'B 會員' as 連線, clock_timestamp() as 已提交;
