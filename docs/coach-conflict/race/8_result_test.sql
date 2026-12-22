select l.round, l.conn, l.pid, to_char(l.call_start at time zone 'Asia/Taipei','HH24:MI:SS.MS') call_start,
       to_char(l.call_end at time zone 'Asia/Taipei','HH24:MI:SS.MS') call_end,
       to_char(l.committed at time zone 'Asia/Taipei','HH24:MI:SS.MS') committed, l.result,
       (select count(*) from public.bookings b where b.date=date '2027-03-15'+l.round and b.coach_id='e_c2' and b.start_time='10:00' and b.status::text<>'cancelled') rows_that_day
  from public._cct_race_log l order by l.round, l.call_start;
