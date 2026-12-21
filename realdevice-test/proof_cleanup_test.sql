-- 只給測試庫、跑完整支回復（最後一定會出現「PROOF_RESULT」錯誤，那是故意的，什麼都不會留下）。
-- 先套用 setup_test.sql 再跑這支。用另一個本輪 pr7rd-proof、另一天 2027-03-02 做一份小資料，證明清理只認核准的確切 ID 和快照：
--   A. 備註帶 PR7RD-R4 的預約只進待核對清單，不會自動進可清理清單。
--   B. 核准只收待核對清單裡、測試帳號建立的確切 ID；不在清單、不是測試帳號建立、或整批裡有一筆不過，都不收。
--   C. 正常清理：只刪占位、核准的預約和它們快照裡的扣堂紀錄；沒核准的測試預約、無關預約和它的扣堂紀錄都留著；測試票放回原值；
--      本輪補的證明場地拿掉；清理期間預約表和場地表都在同一把鎖下；12/29 那 14 筆占位沒被碰。
--   E. 場地：準備後被改過 → 整支停、場地留著；有本輪以外的預約用到 → 清理照做、場地留著、那筆預約也留著。
--      用到的預約是舊寫法（'ZZPFV-01'、' Zzpfv ' 只寫場地類型、'zzpfv 1'）也一樣算用到，台號照預約系統的 fn_venue_unit_norm 轉換後比。
--   D. 占位改日期／改時段／改台號／被刪、核准後改期、核准後多一筆扣堂、本輪外用測試票扣堂、測試票狀態被改、測試票啟用時間被改：
--      清理整支停，占位、預約、扣堂紀錄全部留著，被改的票券狀態和啟用時間也留著、不會被蓋回舊值。
do $p$
declare
  v_run constant text := 'pr7rd-proof';
  v_date constant date := '2027-03-02';
  pt constant text := 'TK-mrudybzs5af0';
  sf constant text := 'TK-19f7aa9231bf8ff';
  v_fd uuid; v_mem uuid; lu_tk text; lu_mem text; pt0 int; r4_before jsonb;
  res text[] := '{}'; sc text; m text; ok boolean; fails int := 0;
begin
  if (select md5(system_identifier::text) from pg_control_system())<>'dd3f15b319b142c234259b5746560bc2' then raise exception 'TEST_ONLY'; end if;
  if exists (select 1 from bookings where date=v_date or id like 'zzpf-%') then raise exception '2027-03-02 已有資料，停止'; end if;
  select id into v_fd from auth.users where email='fd@staff.yugym.local';
  select id into v_mem from auth.users where email='0900000001@member.yugym.local';
  select id, member_id into lu_tk, lu_mem from member_tickets where member_id<>'m_reg' and status='usable' order by id limit 1;
  select sessions_remaining into pt0 from member_tickets where id=pt;
  select jsonb_agg(to_jsonb(b) order by b.id) into r4_before from bookings b where b.date='2026-12-29';

  insert into venues(id,name,capacity,categories,active,sort_order) values ('zzpfv','證明場地',1,'["私人教練"]'::jsonb,false,99);
  insert into public._vwh_rd_run(run_id, started_at, seed_ids, tester_uids, tickets, venues, test_date) values (v_run, now(),
    array['zzpf-s1','zzpf-s2','zzpf-s3'], array[v_fd, v_mem],
    jsonb_build_object(pt, jsonb_build_object('before',(select to_jsonb(t) from member_tickets t where id=pt),'after_setup',(select to_jsonb(t) from member_tickets t where id=pt)),
                       sf, jsonb_build_object('before',(select to_jsonb(t) from member_tickets t where id=sf),'after_setup',(select to_jsonb(t) from member_tickets t where id=sf))),
    jsonb_build_object('added', '["zzpfv"]'::jsonb, 'after_setup', jsonb_build_object('zzpfv', (select to_jsonb(v) from venues v where v.id='zzpfv'))), v_date);
  insert into bookings(id,member_id,coach_id,category,date,start_time,duration,status,venue_unit,note) values
    ('zzpf-s1',null,'e_admin','私人教練',v_date,'10:00',60,'booked','multi_1','證明占位'),
    ('zzpf-s2',null,'e_admin','私人教練',v_date,'11:00',60,'booked','multi_2','證明占位'),
    ('zzpf-s3',null,'e_admin','自主訓練',v_date,'12:00',60,'booked','treadmill_1','證明占位');
  insert into public._vwh_rd_ids(run_id, booking_id, how, snap, logs)
    select v_run, b.id, 'seed', to_jsonb(b), '[]'::jsonb from bookings b where b.id in ('zzpf-s1','zzpf-s2','zzpf-s3');

  -- 測試帳號（櫃台F）新增兩筆：T1 用私人教練票並扣 1 堂，T2 沒用票。兩筆備註都帶 PR7RD-R4。
  perform set_config('request.jwt.claims', json_build_object('sub',v_fd,'role','authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_fd::text, true);
  insert into bookings(id,member_id,coach_id,ticket_id,category,date,start_time,duration,status,venue_unit,note) values
    ('zzpf-t1','m_reg','e_coach',pt,'私人教練',v_date,'15:00',60,'booked','multi_1','真機點驗 PR7RD-R4'),
    ('zzpf-t2','m_reg','e_coach',null,'私人教練',v_date,'16:00',60,'booked','multi_1','PR7RD-R4');
  insert into ticket_logs(id,ticket_id,action,delta,booking_id,operator,note) values ('zzpf-l1',pt,'deduct',-1,'zzpf-t1','proof','證明');
  update member_tickets set sessions_remaining=sessions_remaining-1 where id=pt;
  -- 不是測試帳號：同一天一筆無關預約 U1，用別人的票並有扣堂紀錄
  perform set_config('request.jwt.claims', '', true);
  perform set_config('request.jwt.claim.sub', '', true);
  insert into bookings(id,member_id,coach_id,ticket_id,category,date,start_time,duration,status,venue_unit,note) values
    ('zzpf-u1',lu_mem,'e_coach',lu_tk,'私人教練',v_date,'17:00',60,'booked','multi_2','無關預約 PR7RD-R4');
  insert into ticket_logs(id,ticket_id,action,delta,booking_id,operator,note) values ('zzpf-lu1',lu_tk,'deduct',-1,'zzpf-u1','proof','證明');

  -- A
  ok := (select count(*) from public._vwh_rd_candidates where run_id=v_run and booking_id in ('zzpf-t1','zzpf-t2','zzpf-u1'))=3
        and not exists (select 1 from public._vwh_rd_ids where run_id=v_run and booking_id in ('zzpf-t1','zzpf-t2','zzpf-u1'));
  res := res || format('%s A 備註帶 PR7RD-R4 的 3 筆只進待核對清單、不在可清理清單', case when ok then 'PASS' else 'FAIL' end);

  -- B
  begin perform public.fn_pr7rd_approve(array['zzpf-u1'], v_run); res := res || 'FAIL B1 非測試帳號建立的 U1 被收了'::text;
  exception when others then res := res || ('PASS B1 非測試帳號建立的 U1 不收：'||sqlerrm); end;
  begin perform public.fn_pr7rd_approve(array['zzpf-none'], v_run); res := res || 'FAIL B2 不在待核對清單的 ID 被收了'::text;
  exception when others then res := res || ('PASS B2 不在待核對清單的 ID 不收：'||sqlerrm); end;
  begin perform public.fn_pr7rd_approve(array['zzpf-t2','zzpf-u1'], v_run); res := res || 'FAIL B3 整批有一筆不過卻收了'::text;
  exception when others then
    res := res || format('%s B3 T2＋U1 一起核准整批不收（T2 也沒進清單）：%s',
      case when not exists (select 1 from public._vwh_rd_ids where run_id=v_run and booking_id='zzpf-t2') then 'PASS' else 'FAIL' end, sqlerrm); end;
  begin perform public.fn_pr7rd_approve(array['zzpf-s1'], v_run); res := res || 'FAIL B4 占位被重複核准'::text;
  exception when others then res := res || ('PASS B4 占位不能再核准：'||sqlerrm); end;
  perform public.fn_pr7rd_approve(array['zzpf-t1'], v_run);
  ok := exists (select 1 from public._vwh_rd_ids where run_id=v_run and booking_id='zzpf-t1' and how='approved'
                and snap=(select to_jsonb(b) from bookings b where b.id='zzpf-t1') and jsonb_array_length(logs)=1);
  res := res || format('%s B5 T1 核准入清單，快照＝現在整列＋1 筆扣堂紀錄', case when ok then 'PASS' else 'FAIL' end);

  -- C、D：每個情境做完都回復，下一個情境從同一份資料開始
  foreach sc in array array['C 正常清理','D1 占位改日期','D2 占位改時段','D3 占位改台號','D4 占位被刪','D5 核准後改期','D6 核准後多一筆扣堂','D7 本輪外用測試票扣堂','D8 測試票狀態被改','D9 測試票啟用時間被改','E1 場地準備後被改','E2 本輪外預約用到場地','E3 舊寫法 ZZPFV-01 用到場地','E4 舊寫法只寫場地類型用到場地','E5 舊寫法 zzpfv 1 用到場地'] loop
    begin
      case sc
        when 'D1 占位改日期' then update bookings set date='2027-03-03' where id='zzpf-s1';
        when 'D2 占位改時段' then update bookings set start_time='10:30' where id='zzpf-s1';
        when 'D3 占位改台號' then update bookings set venue_unit='multi_3' where id='zzpf-s1';
        when 'D4 占位被刪' then delete from bookings where id='zzpf-s3';
        when 'D5 核准後改期' then update bookings set start_time='18:00' where id='zzpf-t1';
        when 'D6 核准後多一筆扣堂' then
          insert into ticket_logs(id,ticket_id,action,delta,booking_id,operator,note) values ('zzpf-l1b',pt,'deduct',-1,'zzpf-t1','proof','多一筆');
          update member_tickets set sessions_remaining=sessions_remaining-1 where id=pt;
        when 'D7 本輪外用測試票扣堂' then
          insert into bookings(id,member_id,coach_id,ticket_id,category,date,start_time,duration,status,venue_unit,note) values
            ('zzpf-u2','m_reg','e_coach',pt,'私人教練','2027-03-09','15:00',60,'booked','multi_1','本輪外');
          insert into ticket_logs(id,ticket_id,action,delta,booking_id,operator,note) values ('zzpf-lu2',pt,'deduct',-1,'zzpf-u2','proof','本輪外');
          update member_tickets set sessions_remaining=sessions_remaining-1 where id=pt;
        when 'D8 測試票狀態被改' then update member_tickets set status='expired' where id=pt;
        when 'D9 測試票啟用時間被改' then update member_tickets set activated_at='2027-03-02 01:23:45+00' where id=sf;
        when 'E1 場地準備後被改' then update venues set name='證明場地（改過）' where id='zzpfv';
        when 'E2 本輪外預約用到場地' then
          alter table bookings disable trigger trg_bookings_venue_whole_hour;
          insert into bookings(id,member_id,coach_id,category,date,start_time,duration,status,venue_unit,note) values
            ('zzpf-u3',null,'e_admin','私人教練','2027-03-10','10:00',60,'booked','zzpfv_1','本輪外用證明場地');
          alter table bookings enable trigger trg_bookings_venue_whole_hour;
        when 'E3 舊寫法 ZZPFV-01 用到場地', 'E4 舊寫法只寫場地類型用到場地', 'E5 舊寫法 zzpfv 1 用到場地' then
          alter table bookings disable trigger trg_bookings_venue_whole_hour;
          insert into bookings(id,member_id,coach_id,category,date,start_time,duration,status,venue_unit,note) values
            ('zzpf-u3',null,'e_admin','私人教練','2027-03-10','10:00',60,'booked',
             case sc when 'E3 舊寫法 ZZPFV-01 用到場地' then 'ZZPFV-01' when 'E4 舊寫法只寫場地類型用到場地' then ' Zzpfv ' else 'zzpfv 1' end, '本輪外舊寫法');
          alter table bookings enable trigger trg_bookings_venue_whole_hour;
        else null;
      end case;
      begin
        perform * from public.fn_pr7rd_cleanup(true, v_run);
        m := '清理完成';
      exception when others then m := '整支停：'||sqlerrm;
      end;
      if sc = 'C 正常清理' or sc like 'E2%' or sc like 'E3%' or sc like 'E4%' or sc like 'E5%' then
        ok := m='清理完成'
          and exists (select 1 from pg_locks where pid=pg_backend_pid() and granted and mode='ShareRowExclusiveLock' and relation='public.venues'::regclass)
          and exists (select 1 from pg_locks where pid=pg_backend_pid() and granted and mode='ShareRowExclusiveLock' and relation='public.bookings'::regclass)
          and (case when sc='C 正常清理' then not exists (select 1 from venues where id='zzpfv')
                    else exists (select 1 from venues where id='zzpfv') and exists (select 1 from bookings where id='zzpf-u3') end)
          and not exists (select 1 from bookings where id in ('zzpf-s1','zzpf-s2','zzpf-s3','zzpf-t1'))
          and not exists (select 1 from ticket_logs where id='zzpf-l1')
          and exists (select 1 from bookings where id='zzpf-t2')
          and exists (select 1 from bookings where id='zzpf-u1') and exists (select 1 from ticket_logs where id='zzpf-lu1')
          and (select sessions_remaining from member_tickets where id=pt)=pt0;
        m := m || format('；證明場地%s；預約表和場地表在同一把鎖下', case when exists (select 1 from venues where id='zzpfv') then '保留' else '已拿掉' end)
               || format('；剩下 T2=%s U1=%s U1扣堂=%s，私人教練票 %s 堂（原 %s）', 
          (select count(*) from bookings where id='zzpf-t2'), (select count(*) from bookings where id='zzpf-u1'),
          (select count(*) from ticket_logs where id='zzpf-lu1'), (select sessions_remaining from member_tickets where id=pt), pt0);
      else
        ok := m like '整支停：%'
          and (select count(*) from bookings where id in ('zzpf-s1','zzpf-s2','zzpf-s3')) = case when sc='D4 占位被刪' then 2 else 3 end
          and exists (select 1 from bookings where id='zzpf-t1') and exists (select 1 from ticket_logs where id='zzpf-l1')
          and exists (select 1 from bookings where id='zzpf-t2')
          and exists (select 1 from bookings where id='zzpf-u1') and exists (select 1 from ticket_logs where id='zzpf-lu1')
          and (sc<>'D7 本輪外用測試票扣堂' or (exists (select 1 from bookings where id='zzpf-u2') and exists (select 1 from ticket_logs where id='zzpf-lu2')))
          and (sc<>'D1 占位改日期' or exists (select 1 from bookings where id='zzpf-s1' and date='2027-03-03'))
          and (sc<>'D3 占位改台號' or exists (select 1 from bookings where id='zzpf-s1' and venue_unit='multi_3'))
          and (sc<>'D8 測試票狀態被改' or exists (select 1 from member_tickets where id=pt and status='expired'))
          and (sc<>'D9 測試票啟用時間被改' or exists (select 1 from member_tickets where id=sf and activated_at='2027-03-02 01:23:45+00'))
          and (sc<>'E1 場地準備後被改' or exists (select 1 from venues where id='zzpfv' and name='證明場地（改過）'));
      end if;
      ok := ok and (select jsonb_agg(to_jsonb(b) order by b.id) from bookings b where b.date='2026-12-29') is not distinct from r4_before;
      if not ok then fails := fails + 1; end if;
      res := res || format('%s %s：%s', case when ok then 'PASS' else 'FAIL' end, sc, m);
      raise exception 'SCN_ROLLBACK';
    exception when others then
      if sqlerrm <> 'SCN_ROLLBACK' then fails := fails + 1; res := res || format('FAIL %s 例外：%s', sc, sqlerrm); end if;
    end;
  end loop;
  fails := fails + (select count(*) from unnest(res) x where x like 'FAIL%' and x not like 'FAIL D%' and x not like 'FAIL C%' and x not like 'FAIL E%');
  raise exception E'PROOF_RESULT（故意整支回復，測試庫沒有留下任何東西）失敗 % 項\n%', fails, array_to_string(res, E'\n');
end $p$;
