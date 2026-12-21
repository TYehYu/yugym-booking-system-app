-- 每一輪跑完看結果：2027-01-14 16:00 訓練架 3 只能有一筆；只有贏家那張票少一堂、多一筆扣堂紀錄。
select id, member_id, coach_id, category, start_time, venue_unit, status, created_at
  from bookings where date='2027-01-14' order by created_at;
select count(*) as 訓練架3筆數 from bookings where date='2027-01-14' and start_time='16:00' and venue_unit='multi_3' and status::text<>'cancelled';
select id, sessions_remaining as 現在, (select (v->>'sessions_remaining') from public._vwh_race_state where k=case id when 'TEST-PT10' then 'tk_pt' else 'tk_member' end) as 測試前原值
  from member_tickets where id in ('TEST-PT10','TK-19f7aa9231bf8ff');
select ticket_id, count(*) as 這一天的扣堂紀錄 from ticket_logs
  where booking_id in (select id from bookings where date='2027-01-14') group by ticket_id;
