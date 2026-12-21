-- 只給測試庫：點驗完只清本輪資料——2026-12-29 的預約與它們的扣堂紀錄、兩張測試票放回原值、補上的場地拿掉。
do $t$
declare s jsonb;
begin
  if (select md5(system_identifier::text) from pg_control_system())<>'dd3f15b319b142c234259b5746560bc2' then raise exception 'TEST_ONLY'; end if;
  delete from ticket_logs where booking_id in (select id from bookings where date='2026-12-29');
  delete from bookings where date='2026-12-29';
  select v into s from public._vwh_rd_state where k='tk_self';
  if s is not null then update member_tickets set sessions_remaining=(s->>'sessions_remaining')::int, expire_date=(s->>'expire_date')::date where id='TK-19f7aa9231bf8ff'; end if;
  select v into s from public._vwh_rd_state where k='tk_pt';
  if s is not null then update member_tickets set sessions_remaining=(s->>'sessions_remaining')::int, expire_date=(s->>'expire_date')::date where id='TK-mrudybzs5af0'; end if;
  select v into s from public._vwh_rd_state where k='venues_added';
  if s is not null and jsonb_typeof(s)='array' then delete from venues where id in (select jsonb_array_elements_text(s)); end if;
  drop table if exists public._vwh_rd_state;
end $t$;
select (select count(*) from bookings where date='2026-12-29') 剩下筆數,
       (select string_agg(id||':'||sessions_remaining||':'||coalesce(expire_date::text,'-'),' ') from member_tickets where id in ('TK-19f7aa9231bf8ff','TK-mrudybzs5af0')) 票券,
       (select string_agg(id,',') from venues) 場地;
