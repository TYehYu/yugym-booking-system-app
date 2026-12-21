-- 連線 A：櫃檯新增（用 e_fd 的登入身分呼叫 fn_create_booking，跟前端同一支）。
-- 第一輪：先跑 A，5 秒內在另一個視窗跑 B。第二輪（9_cleanup 之後重跑 0_setup）：先跑 B，再跑 A。
-- 拿到結果後交易會再開著 8 秒才提交，讓兩邊的交易確實重疊。
begin;
select set_config('request.jwt.claim.sub',(select auth_id::text from employees where id='e_fd'),true),
       set_config('request.jwt.claims',jsonb_build_object('sub',(select auth_id from employees where id='e_fd'),'role','authenticated')::text,true);
set local role authenticated;
select 'A 櫃檯' as 連線, pg_backend_pid() as pid, clock_timestamp() as 呼叫開始,
       fn_create_booking('m19f9471f2d33536','zz-draft-gate-target-20261201','私人教練','coaching_session','2027-01-14','16:00',60,
                         'general','general_area',null,'TEST-PT10','zzr-desk-'||txid_current(),'multi_3') as 回傳,
       clock_timestamp() as 呼叫結束;
select pg_sleep(8);
commit;
select 'A 櫃檯' as 連線, clock_timestamp() as 已提交;
