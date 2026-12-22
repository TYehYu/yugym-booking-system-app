-- 全部移除：排程、外掛、程序、紀錄表、測試預約、候選觸發器（同退回檔）
do $s$ begin
  if (select md5(system_identifier::text) from pg_control_system())<>'dd3f15b319b142c234259b5746560bc2' then raise exception 'TEST_ONLY'; end if;
end $s$;
select cron.unschedule(jobname) from cron.job where jobname like 'cct-race-%';
drop extension if exists pg_cron;
drop procedure if exists public._cct_race_run(int,text,float8,float8);
drop table if exists public._cct_race_log;
delete from public.bookings where id like 'cct3-%';
drop trigger if exists trg_bookings_coach_conflict on public.bookings;
drop function if exists public.fn_bookings_coach_conflict();
