-- 只給測試庫、只讀：點驗中隨時看本輪 pr7rd-r4-20261221 的預約、台號、兩張測試票的堂數與扣堂紀錄。
select i.how 來源, b.id, b.date 日期, b.start_time 時間, coalesce(b.venue_unit,'（場地未記錄）') 台號, b.status::text 狀態,
       coalesce(b.member_id,'-') 會員, coalesce(b.coach_id,'-') 教練, coalesce(b.ticket_id,'-') 票, left(coalesce(b.note,''),20) 備註
  from public._vwh_rd_ids i left join bookings b on b.id=i.booking_id
 where i.run_id='pr7rd-r4-20261221' order by b.date, b.start_time, b.id;
select t.key 票, (m.sessions_remaining) 現在堂數, (t.value->'after_setup'->>'sessions_remaining')::int 準備後堂數,
       (select coalesce(sum(l.delta),0) from ticket_logs l where l.ticket_id=t.key and l.booking_id in (select booking_id from public._vwh_rd_ids where run_id=r.run_id)) 本輪增減,
       (select count(*) from ticket_logs l where l.ticket_id=t.key and l.booking_id in (select booking_id from public._vwh_rd_ids where run_id=r.run_id)) 本輪扣堂紀錄筆數
  from public._vwh_rd_run r cross join jsonb_each(r.tickets) t join member_tickets m on m.id=t.key
 where r.run_id='pr7rd-r4-20261221';
