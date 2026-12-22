-- 只給測試庫：兩條獨立連線同時排同一位教練（魚太太 12/22 同意在測試庫暫裝 pg_cron，跑完移除）。
-- pg_cron 在這個專案 cron.use_background_workers=off：每個工作自己開一條連線＝兩條獨立連線、兩個交易。
-- 兩邊都用櫃檯 zz-ui-desk-20261203 的身分（authenticated＋RLS，像兩台裝置），同一位教練 e_c2、同一時段、**不同場地**
-- （訓練架 1 vs 跑步機 1），所以只有教練規則能擋。不用 PR #7 真機點驗的帳號與 12/29，不碰票券。
-- 順序：0_setup → 1_schedule（第一輪 A 先、第二輪 B 先）→ 8_result → 9_cleanup。
do $s$ begin
  if (select md5(system_identifier::text) from pg_control_system())<>'dd3f15b319b142c234259b5746560bc2' then raise exception 'TEST_ONLY'; end if;
end $s$;
-- 先套 docs/migrations/20261222_coach_conflict_guard.sql 的 begin…commit 區塊（候選觸發器）
create table if not exists public._cct_race_log(round int, conn text, pid int, call_start timestamptz, call_end timestamptz,
  committed timestamptz, result text, primary key(round, conn));
grant select, insert, update on public._cct_race_log to authenticated;
create or replace procedure public._cct_race_run(p_round int, p_conn text, p_delay float8, p_hold float8)
language plpgsql
as $p$
declare res text; u text; d date := date '2027-03-15' + p_round;
begin
  if (select md5(system_identifier::text) from pg_control_system())<>'dd3f15b319b142c234259b5746560bc2' then raise exception 'TEST_ONLY'; end if;
  if exists (select 1 from public._cct_race_log where round=p_round and conn=p_conn) then return; end if;   -- 每邊只跑一次
  perform pg_sleep(p_delay);                                                                                -- 後按的那邊晚幾秒
  insert into public._cct_race_log(round,conn,pid,call_start) values (p_round,p_conn,pg_backend_pid(),clock_timestamp());
  select auth_id::text into u from public.employees where id='zz-ui-desk-20261203';
  perform set_config('request.jwt.claim.sub',u,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated')::text,true);
  set local role authenticated;
  begin
    insert into public.bookings(id,coach_id,category,date,start_time,duration,status,venue_unit)
    values ('cct3-'||p_round||'-'||left(p_conn,1),'e_c2','私人教練',d,'10:00',60,'booked',
            case when left(p_conn,1)='A' then 'multi_1' else 'treadmill_1' end);
    res := 'ok';
  exception when others then res := sqlerrm; end;
  reset role;   -- 新表會被自動開 RLS：紀錄要用後端身分寫，不然櫃檯身分更新 0 筆、結果欄空白（第一次試跑就是這樣）
  update public._cct_race_log set result=res, call_end=clock_timestamp() where round=p_round and conn=p_conn;
  perform pg_sleep(p_hold);                                                                                 -- 交易開著，讓兩邊重疊
  commit;
  update public._cct_race_log set committed=clock_timestamp() where round=p_round and conn=p_conn;
  commit;
end
$p$;
revoke all on procedure public._cct_race_run(int,text,float8,float8) from public, anon, authenticated;
