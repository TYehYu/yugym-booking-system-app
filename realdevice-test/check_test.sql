-- 只給測試庫：點驗中隨時看 2026-12-29 的預約、台號、兩張測試票的堂數與扣堂紀錄。
select to_char(created_at at time zone 'Asia/Taipei','HH24:MI:SS') 建立, id, coalesce(member_id,'-') 會員, coalesce(coach_id,'-') 教練, category::text 課別,
       start_time 時間, coalesce(venue_unit,'（場地未記錄）') 台號, status::text 狀態, coalesce(ticket_id,'-') 票, left(coalesce(note,''),20) 備註
  from bookings where date='2026-12-29' order by start_time, id;
select t.id 票, t.sessions_remaining 現在堂數, (s.v->>'sessions_remaining') 點驗前,
       (select count(*) from ticket_logs l where l.ticket_id=t.id) 扣堂紀錄總數
  from member_tickets t join public._vwh_rd_state s on s.k=case t.id when 'TK-19f7aa9231bf8ff' then 'tk_self' else 'tk_pt' end
 where t.id in ('TK-19f7aa9231bf8ff','TK-mrudybzs5af0');
