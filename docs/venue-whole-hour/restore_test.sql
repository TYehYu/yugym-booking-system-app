-- 只給測試庫：把 install_test.sql 改的東西放回原樣（拿掉觸發器、fn_create_booking 回到原本 12 參數的定義）。
do $t$
declare d text;
begin
  if (select system_identifier::text from pg_control_system())<>'7662742571317219726' then raise exception 'TEST_ONLY'; end if;
  select def into d from public._vwh_backup where k='fn_create_booking';
  if d is null then raise exception 'NO_BACKUP'; end if;
  execute 'drop trigger if exists trg_bookings_venue_whole_hour on public.bookings';
  execute 'drop function if exists public.fn_bookings_venue_whole_hour()';
  execute 'drop function if exists public.fn_create_booking(text,text,text,text,date,text,integer,text,text,text,text,text,text)';
  execute d;
  execute 'grant execute on function public.fn_create_booking(text,text,text,text,date,text,integer,text,text,text,text,text) to anon, authenticated, service_role';
  execute 'drop table public._vwh_backup';
end $t$;
