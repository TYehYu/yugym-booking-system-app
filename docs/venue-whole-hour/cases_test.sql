-- 只給測試庫：PR #7 場地整段檢查的實際流程驗證。整個區塊最後故意丟出例外，所有測試資料一起回滾，測試庫不留任何一筆。
-- 結果寫在例外訊息裡（RESULT [...]）。
do $t$
declare
  D date := '2027-01-13';
  out jsonb := '[]';
  r jsonb; v text; n0 int; n1 int; l0 int; l1 int; s0 int; s1 int; bid text; b2 text; ok boolean;
  ufd uuid; umem uuid;
begin
  if (select system_identifier::text from pg_control_system())<>'7662742571317219726' then raise exception 'TEST_ONLY'; end if;
  select auth_id into ufd from employees where id='e_fd';
  select auth_id into umem from members where id='m_reg';
  update member_tickets set expire_date='2027-12-31' where id in ('TK-19f7aa9231bf8ff');

  -- 先把這一天清空（只在這個回滾的交易裡）
  delete from bookings where date=D;

  -- 固定占位：訓練架 1 10:00、訓練架 2 9:30（到 10:30）、訓練架 2 11:00
  insert into bookings(id,member_id,coach_id,category,date,start_time,duration,status,venue_unit,created_at) values
    ('zzv-a',null,'e_coach','私人教練',D,'10:00',60,'booked','multi_1',now()),
    ('zzv-b',null,'e_coach','私人教練',D,'09:30',60,'booked','multi_2',now()),
    ('zzv-c',null,'e_coach','私人教練',D,'11:00',60,'booked','multi_2',now());

  perform set_config('request.jwt.claim.sub',ufd::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',ufd,'role','authenticated')::text,true);

  -- ① 櫃檯新增（RPC）存實際台號
  select sessions_remaining into s0 from member_tickets where id='TEST-PT10';
  select count(*) into l0 from ticket_logs where ticket_id='TEST-PT10';
  r := fn_create_booking('m19f9471f2d33536','e_coach','私人教練','coaching_session',D,'14:00',60,'general','general_area',null,'TEST-PT10','zzv-key-1','multi_3');
  bid := r->>'booking_id';
  select venue_unit into v from bookings where id=bid;
  select sessions_remaining into s1 from member_tickets where id='TEST-PT10';
  select count(*) into l1 from ticket_logs where ticket_id='TEST-PT10';
  out := out || jsonb_build_object('n','櫃檯新增：重新讀這一筆，台號是訓練架 3（不是一般區）、扣 1 堂、有扣堂紀錄','pass',(r->>'ok')='true' and v='multi_3' and s1=s0-1 and l1=l0+1,'d',jsonb_build_object('r',r,'unit',v,'s',s0||'→'||s1,'logs',l0||'→'||l1));

  -- 同一次操作重送（前端重算出別台）：回 already，台號不變、不重扣
  r := fn_create_booking('m19f9471f2d33536','e_coach','私人教練','coaching_session',D,'14:00',60,'general','general_area',null,'TEST-PT10','zzv-key-1','multi_1');
  select venue_unit into v from bookings where id=bid;
  select sessions_remaining into s1 from member_tickets where id='TEST-PT10';
  out := out || jsonb_build_object('n','同一次操作重送：回傳同一筆，台號仍是訓練架 3，不重扣','pass',(r->>'already')='true' and v='multi_3' and s1=s0-1,'d',r);

  -- ② 櫃檯新增到半小時重疊的台（訓練架 1 10:30，換一位沒課的教練，免得先被「教練同時段」擋下）→ 擋下，沒建、沒扣
  select count(*) into n0 from bookings where date=D;
  select sessions_remaining into s0 from member_tickets where id='TEST-PT10';
  select count(*) into l0 from ticket_logs where ticket_id='TEST-PT10';
  r := fn_create_booking('m19f9471f2d33536','zz-draft-gate-target-20261201','私人教練','coaching_session',D,'10:30',60,'general','general_area',null,'TEST-PT10','zzv-key-2','multi_1');
  select count(*) into n1 from bookings where date=D;
  select sessions_remaining into s1 from member_tickets where id='TEST-PT10';
  select count(*) into l1 from ticket_logs where ticket_id='TEST-PT10';
  out := out || jsonb_build_object('n','櫃檯新增到只空半小時的台：擋下 VENUE.UNIT_BUSY，沒有建、沒有扣堂','pass',(r->>'ok')='false' and r->>'error_code' like 'VENUE.UNIT_BUSY%' and n1=n0 and s1=s0 and l1=l0,'d',jsonb_build_object('r',r,'n',n0||'→'||n1,'s',s0||'→'||s1,'logs',l0||'→'||l1));

  -- 同一位教練改送整段有空的訓練架 2：成功（第二次跑時補的一項）
  r := fn_create_booking('m19f9471f2d33536','zz-draft-gate-target-20261201','私人教練','coaching_session',D,'12:00',60,'general','general_area',null,'TEST-PT10','zzv-key-3','multi_2');
  select venue_unit into v from bookings where id=r->>'booking_id';
  out := out || jsonb_build_object('n','同一位教練改約 12:00 整段有空的訓練架 2：成功，存的是訓練架 2','pass',(r->>'ok')='true' and v='multi_2','d',r);

  -- 前後相接不算撞：訓練架 2 10:30～11:00 空不到一小時 → 擋；訓練架 1 11:00 起整段空 → 可以
  begin
    insert into bookings(id,coach_id,category,date,start_time,duration,status,venue_unit,created_at) values('zzv-d','e_coach','私人教練',D,'11:00',60,'booked','multi_1',now());
    ok:=true;
  exception when others then ok:=false; end;
  out := out || jsonb_build_object('n','前一堂 11:00 結束、下一堂 11:00 開始不算撞（直接寫入，等同櫃檯 dbPut）','pass',ok);

  -- ③ 搶最後一台：訓練架 1、2、教室 16:00 都滿，只剩訓練架 3；先櫃檯、後會員
  insert into bookings(id,coach_id,category,date,start_time,duration,status,venue_unit,created_at) values
    ('zzv-e','e_coach','私人教練',D,'16:00',60,'booked','multi_1',now()),
    ('zzv-f','e_coach','私人教練',D,'16:00',60,'booked','multi_2',now()),
    ('zzv-g','e_coach','私人教練',D,'16:00',60,'booked','group_1',now());
  insert into bookings(id,coach_id,category,date,start_time,duration,status,venue_unit,created_at) values('zzv-desk','e_coach','私人教練',D,'16:00',60,'booked','multi_3',now());
  perform set_config('request.jwt.claim.sub',umem::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',umem,'role','authenticated')::text,true);
  select sessions_remaining into s0 from member_tickets where id='TK-19f7aa9231bf8ff';
  r := fn_member_self_book(D,'16:00','TK-19f7aa9231bf8ff','multi_3',null,1);
  select sessions_remaining into s1 from member_tickets where id='TK-19f7aa9231bf8ff';
  select count(*) into n1 from bookings where date=D and start_time='16:00' and venue_unit='multi_3' and status::text<>'cancelled';
  out := out || jsonb_build_object('n','搶最後一台（櫃檯先）：會員自助預約被擋，訓練架 3 只有一筆、會員沒被扣點','pass',(r->>'ok')='false' and n1=1 and s1=s0,'d',jsonb_build_object('r',r,'rows',n1,'s',s0||'→'||s1));

  -- 反過來：會員先、櫃檯後（17:00 同樣只剩訓練架 3）
  insert into bookings(id,coach_id,category,date,start_time,duration,status,venue_unit,created_at) values
    ('zzv-h','e_coach','私人教練',D,'17:00',60,'booked','multi_1',now()),
    ('zzv-i','e_coach','私人教練',D,'17:00',60,'booked','multi_2',now()),
    ('zzv-j','e_coach','私人教練',D,'17:00',60,'booked','group_1',now());
  r := fn_member_self_book(D,'17:00','TK-19f7aa9231bf8ff','multi_3',null,1);
  begin
    insert into bookings(id,coach_id,category,date,start_time,duration,status,venue_unit,created_at) values('zzv-desk2','e_coach','私人教練',D,'17:00',60,'booked','multi_3',now());
    ok:=true; v:='';
  exception when others then ok:=false; v:=sqlerrm; end;
  select count(*) into n1 from bookings where date=D and start_time='17:00' and venue_unit='multi_3' and status::text<>'cancelled';
  out := out || jsonb_build_object('n','搶最後一台（會員先）：櫃檯寫入被擋 VENUE.UNIT_BUSY，訓練架 3 只有一筆','pass',(r->>'ok')='true' and not ok and v like 'VENUE.UNIT_BUSY%' and n1=1,'d',jsonb_build_object('member',r,'desk_err',v,'rows',n1));

  -- 鎖：寫入當下拿了「這一天」的交易鎖（兩邊真的同時送出時，後到的會排隊等先到的寫完再檢查）
  select count(*) into n1 from pg_locks where locktype='advisory' and pid=pg_backend_pid() and granted;
  out := out || jsonb_build_object('n','寫入時拿了這一天的交易鎖（同時送出會排隊）','pass',n1>=1,'d',n1);

  -- ④ 改期／拖曳／換場地失敗：原預約、台號、扣堂紀錄都不變（bid＝①建的那筆，14:00 訓練架 3）
  perform set_config('request.jwt.claim.sub',ufd::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',ufd,'role','authenticated')::text,true);
  select sessions_remaining into s0 from member_tickets where id='TEST-PT10';
  select count(*) into l0 from ticket_logs where booking_id=bid;
  begin update bookings set start_time='16:30' where id=bid; ok:=true; v:=''; exception when others then ok:=false; v:=sqlerrm; end;
  select start_time||'|'||venue_unit into v from bookings where id=bid;
  out := out || jsonb_build_object('n','改期／拖曳到 16:30（訓練架 3 被占半小時）：擋下，原本 14:00 訓練架 3 不變','pass',not ok and v='14:00|multi_3','d',v);
  begin update bookings set venue_unit='multi_1', start_time='10:00' where id=bid; ok:=true; exception when others then ok:=false; end;
  select start_time||'|'||venue_unit into v from bookings where id=bid;
  out := out || jsonb_build_object('n','拖曳到 10:00 訓練架 1（有人）：擋下，原預約不變','pass',not ok and v='14:00|multi_3','d',v);
  begin update bookings set venue_unit='multi_2', start_time='10:00' where id=bid; ok:=true; exception when others then ok:=false; end;
  select start_time||'|'||venue_unit into v from bookings where id=bid;
  out := out || jsonb_build_object('n','換場地到訓練架 2（10:00 只空不到一小時）：擋下，原預約不變','pass',not ok and v='14:00|multi_3','d',v);
  select sessions_remaining into s1 from member_tickets where id='TEST-PT10';
  select count(*) into l1 from ticket_logs where booking_id=bid;
  out := out || jsonb_build_object('n','以上失敗後：堂數、這一堂的扣堂紀錄都沒變','pass',s1=s0 and l1=l0,'d',jsonb_build_object('s',s0||'→'||s1,'logs',l0||'→'||l1));
  begin update bookings set start_time='15:00' where id=bid; ok:=true; exception when others then ok:=false; end;
  select start_time||'|'||venue_unit into v from bookings where id=bid;
  out := out || jsonb_build_object('n','改到整段有空的 15:00：成功','pass',ok and v='15:00|multi_3','d',v);

  -- 會員自己改期到被占的台：擋下，原預約不變、點數不變
  perform set_config('request.jwt.claim.sub',umem::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',umem,'role','authenticated')::text,true);
  select id into b2 from bookings where date=D and start_time='17:00' and venue_unit='multi_3' and member_id='m_reg';
  select sessions_remaining into s0 from member_tickets where id='TK-19f7aa9231bf8ff';
  r := fn_member_self_reschedule(b2, D, '16:30', 'multi_1');
  select start_time||'|'||venue_unit into v from bookings where id=b2;
  select sessions_remaining into s1 from member_tickets where id='TK-19f7aa9231bf8ff';
  out := out || jsonb_build_object('n','會員自己改期到 16:30 訓練架 1（被占）：擋下，原本 17:00 訓練架 3 不變、點數不變','pass',coalesce(r->>'ok','false')='false' and v='17:00|multi_3' and s1=s0,'d',jsonb_build_object('r',r,'now',v,'s',s0||'→'||s1));

  -- ⑤ 已經撞號的舊資料：簽到、備註這種沒改時間的寫入照常（不會因為這次的檢查卡住）
  alter table bookings disable trigger trg_bookings_venue_whole_hour;
  insert into bookings(id,coach_id,category,date,start_time,duration,status,venue_unit,created_at) values('zzv-old1','e_coach','私人教練',D,'20:00',60,'booked','multi_3',now()),('zzv-old2','e_coach','私人教練',D,'20:30',60,'booked','multi_3',now());
  alter table bookings enable trigger trg_bookings_venue_whole_hour;
  begin update bookings set note='簽到測試' where id='zzv-old2'; ok:=true; v:=''; exception when others then ok:=false; v:=sqlerrm; end;
  out := out || jsonb_build_object('n','已撞號的舊資料：沒改時間的寫入照常（不卡簽到）','pass',ok,'d',v);
  begin
    insert into bookings(id,coach_id,category,date,start_time,duration,status,venue_unit,created_at)
      select id,coach_id,category,date,start_time,duration,status,venue_unit,created_at from bookings where id='zzv-old2'
      on conflict (id) do update set note='upsert 測試';
    ok:=true; v:='';
  exception when others then ok:=false; v:=sqlerrm; end;
  out := out || jsonb_build_object('n','已撞號的舊資料：dbPut 那種 upsert 整筆回寫也照常','pass',ok,'d',v);

  -- ⑥ 未到課釋出、取消不算、沒台號不檢查
  update bookings set no_show=true where id='zzv-a';
  begin insert into bookings(id,coach_id,category,date,start_time,duration,status,venue_unit,created_at) values('zzv-k','e_coach','私人教練',D,'10:00',60,'booked','multi_1',now()); ok:=true; exception when others then ok:=false; end;
  out := out || jsonb_build_object('n','標了未到課的那台可以再排','pass',ok);
  update bookings set status='cancelled' where id='zzv-c';
  begin update bookings set start_time='11:00', venue_unit='multi_2' where id='zzv-k'; ok:=true; exception when others then ok:=false; end;
  out := out || jsonb_build_object('n','取消的那堂不占台','pass',ok);
  begin insert into bookings(id,coach_id,category,date,start_time,duration,status,venue_unit,created_at) values('zzv-l','e_coach','私人教練',D,'10:00',60,'booked',null,now()); ok:=true; exception when others then ok:=false; end;
  out := out || jsonb_build_object('n','沒有台號的不檢查、不補號（顯示場地未記錄）','pass',ok and (select venue_unit from bookings where id='zzv-l') is null);

  raise exception 'RESULT %', out;
end $t$;
