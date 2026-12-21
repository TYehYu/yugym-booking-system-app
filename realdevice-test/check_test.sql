-- 只給測試庫、只讀：點驗中隨時看本輪 pr7rd-r4-20261221。
-- 第一張表：可清理清單（seed 占位／marker 備註帶 PR7RD-R4／approved 人工核准）。第二張：待核對清單（12/29 或測試帳號新增、但沒標記也沒核准，清理不會刪）。第三張：兩張測試票。
select i.how 來源, b.id, b.date 日期, b.start_time 時間, coalesce(b.venue_unit,'（場地未記錄）') 台號, b.status::text 狀態,
       coalesce(b.member_id,'-') 會員, coalesce(b.coach_id,'-') 教練, coalesce(b.ticket_id,'-') 票, left(coalesce(b.note,''),20) 備註
  from public._vwh_rd_ids i left join bookings b on b.id=i.booking_id
 where i.run_id='pr7rd-r4-20261221' order by b.date, b.start_time, b.id;
select c.why 原因, c.booking_id, b.date 日期, b.start_time 時間, coalesce(b.venue_unit,'（場地未記錄）') 台號, coalesce(b.member_id,'-') 會員,
       coalesce(b.ticket_id,'-') 票, to_char(b.created_at at time zone 'Asia/Taipei','MM-DD HH24:MI:SS') 建立, left(coalesce(b.note,''),20) 備註
  from public._vwh_rd_candidates c left join bookings b on b.id=c.booking_id
 where c.run_id='pr7rd-r4-20261221' and not exists (select 1 from public._vwh_rd_ids i where i.run_id=c.run_id and i.booking_id=c.booking_id)
 order by b.created_at;
select t.key 票, (m.sessions_remaining) 現在堂數, (t.value->'after_setup'->>'sessions_remaining')::int 準備後堂數,
       (select coalesce(sum(l.delta),0) from ticket_logs l where l.ticket_id=t.key and l.booking_id in (select booking_id from public._vwh_rd_ids where run_id=r.run_id)) 本輪增減,
       (select count(*) from ticket_logs l where l.ticket_id=t.key and l.booking_id in (select booking_id from public._vwh_rd_ids where run_id=r.run_id)) 本輪扣堂紀錄筆數
  from public._vwh_rd_run r cross join jsonb_each(r.tickets) t join member_tickets m on m.id=t.key
 where r.run_id='pr7rd-r4-20261221';
