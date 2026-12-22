-- 第一輪（A 先、B 晚 3 秒）：
create extension if not exists pg_cron;
select cron.schedule('cct-race-1a','* * * * *',$$call public._cct_race_run(1,'A 裝置',0,20)$$);
select cron.schedule('cct-race-1b','* * * * *',$$call public._cct_race_run(1,'B 裝置',3,20)$$);
-- 跑完（約 1 分半）unschedule 兩個，再排第二輪（B 先、A 晚 3 秒）：
--   select cron.unschedule('cct-race-1a'); select cron.unschedule('cct-race-1b');
--   select cron.schedule('cct-race-2a','* * * * *',$$call public._cct_race_run(2,'A 裝置',3,20)$$);
--   select cron.schedule('cct-race-2b','* * * * *',$$call public._cct_race_run(2,'B 裝置',0,20)$$);
