-- 只給測試庫：用 pg_cron 開兩條獨立連線搶最後一台（魚太太 12/21 同意在測試庫裝排程外掛，跑完移除）。
-- pg_cron 在這個專案不用背景工作程序（cron.use_background_workers=off），每個工作都是自己開一條連線進資料庫，
-- 所以兩個工作同一分鐘啟動＝兩條獨立連線、兩個交易。
-- 用法：先跑 0_setup_test.sql，再跑這支建程序，接著排兩個工作（見檔尾），跑完看 8_result_test.sql、9_cleanup_test.sql。
create or replace procedure public._vwh_race_run(p_conn text, p_delay float8, p_hold float8)
language plpgsql
as $p$
declare r jsonb; u text;
begin
  if (select md5(system_identifier::text) from pg_control_system())<>'dd3f15b319b142c234259b5746560bc2' then raise exception 'TEST_ONLY'; end if;
  if exists (select 1 from public._vwh_race_log where conn=p_conn) then return; end if;   -- 每邊只跑一次
  perform pg_sleep(p_delay);                                                                -- 後按的那邊晚幾秒
  if p_conn='A 櫃檯' then select auth_id::text into u from employees where id='e_fd';
  else select auth_id::text into u from members where id='m_reg'; end if;
  perform set_config('request.jwt.claim.sub',u,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated')::text,true);
  insert into public._vwh_race_log(conn,pid,call_start) values (p_conn,pg_backend_pid(),clock_timestamp());
  if p_conn='A 櫃檯' then
    r := fn_create_booking('m19f9471f2d33536','zz-draft-gate-target-20261201','私人教練','coaching_session','2027-01-14','16:00',60,
                           'general','general_area',null,'TEST-PT10','zzr-desk-'||txid_current(),'multi_3');
  else
    r := fn_member_self_book('2027-01-14','16:00','TK-19f7aa9231bf8ff','multi_3',null,1);
  end if;
  update public._vwh_race_log set result=r, call_end=clock_timestamp() where conn=p_conn;
  perform pg_sleep(p_hold);                                                                 -- 交易開著，讓兩邊重疊
  commit;
  update public._vwh_race_log set committed=clock_timestamp() where conn=p_conn;
  commit;
end
$p$;
revoke all on procedure public._vwh_race_run(text,float8,float8) from public, anon, authenticated;

-- 第一輪（櫃檯先）：
--   select cron.schedule('vwh-race-a','* * * * *',$$call public._vwh_race_run('A 櫃檯',0,20)$$);
--   select cron.schedule('vwh-race-b','* * * * *',$$call public._vwh_race_run('B 會員',3,20)$$);
-- 第二輪（會員先）：延遲對調（A 3 秒、B 0 秒）。每輪跑完 cron.unschedule 兩個工作。
-- 全部跑完：drop procedure public._vwh_race_run(text,float8,float8); drop extension pg_cron;
