-- 每一輪跑完看結果（一次顯示成一張表）：兩邊的時間與回傳、訓練架 3 筆數、兩張票扣了幾堂、扣堂紀錄。
with st as (select k, (v->>'sessions_remaining')::int as before from public._vwh_race_state where k in ('tk_pt','tk_member'))
select l.conn as 連線, l.pid,
       to_char(l.call_start at time zone 'Asia/Taipei','HH24:MI:SS.MS') as 呼叫開始,
       to_char(l.call_end   at time zone 'Asia/Taipei','HH24:MI:SS.MS') as 呼叫結束,
       to_char(l.committed  at time zone 'Asia/Taipei','HH24:MI:SS.MS') as 已提交,
       l.result->>'ok' as 成功, coalesce(l.result->>'error_code','') as 錯誤碼,
       (select count(*) from bookings where date='2027-01-14' and start_time='16:00' and venue_unit='multi_3' and status::text<>'cancelled') as 訓練架3筆數,
       case l.conn when 'A 櫃檯' then (select before from st where k='tk_pt')||'→'||(select sessions_remaining from member_tickets where id='TEST-PT10')
                   else (select before from st where k='tk_member')||'→'||(select sessions_remaining from member_tickets where id='TK-19f7aa9231bf8ff') end as 堂數,
       (select count(*) from ticket_logs tl join bookings b on b.id=tl.booking_id where b.date='2027-01-14'
          and tl.ticket_id=case l.conn when 'A 櫃檯' then 'TEST-PT10' else 'TK-19f7aa9231bf8ff' end) as 扣堂紀錄
  from public._vwh_race_log l order by l.call_start;
