-- 每一輪之後清掉：刪 2027-01-14 的預約與扣堂紀錄、票券堂數與效期放回、補上的場地拿掉。
do $t$
declare s jsonb;
begin
  if (select md5(system_identifier::text) from pg_control_system())<>'dd3f15b319b142c234259b5746560bc2' then raise exception 'TEST_ONLY'; end if;
  delete from ticket_logs where booking_id in (select id from bookings where date='2027-01-14');
  delete from bookings where date='2027-01-14';
  select v into s from public._vwh_race_state where k='tk_member';
  if s is not null then update member_tickets set sessions_remaining=(s->>'sessions_remaining')::int, expire_date=(s->>'expire_date')::date where id='TK-19f7aa9231bf8ff'; end if;
  select v into s from public._vwh_race_state where k='tk_pt';
  if s is not null then update member_tickets set sessions_remaining=(s->>'sessions_remaining')::int where id='TEST-PT10'; end if;
  select v into s from public._vwh_race_state where k='venues_added';
  if s is not null and jsonb_typeof(s)='array' then delete from venues where id in (select jsonb_array_elements_text(s)); end if;
  drop table if exists public._vwh_race_state;
  drop table if exists public._vwh_race_log;
end $t$;
