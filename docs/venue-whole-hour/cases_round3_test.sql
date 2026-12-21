-- 只給測試庫：PR #7 第三輪，七個入口逐一驗。整個區塊最後故意丟出例外，所有測試資料一起回滾，測試庫不留任何一筆。
-- 先套 sync_round3_test.sql（會員新增／會員換場地／櫃檯新增換成正式庫內容＋第三輪觸發器）。
-- 櫃檯的寫入用登入員工的身分（authenticated＋e_fd），跟前端 dbPut／PATCH 一樣經過資料表權限；
-- 會員的寫入用登入會員的身分呼叫 RPC，跟手機端一樣。結果寫在例外訊息裡（RESULT [...]）。
do $t$
declare
  D date := '2027-01-13';
  out jsonb := '[]';
  r jsonb; v text; e text; n0 int; n1 int; s0 int; s1 int; l0 int; l1 int; ok boolean;
  b1 text; b3 text; m1 text; m7 text; sib7 text;
  ufd uuid; umem uuid;
begin
  if (select md5(system_identifier::text) from pg_control_system())<>'dd3f15b319b142c234259b5746560bc2' then raise exception 'TEST_ONLY'; end if;
  select auth_id into ufd from employees where id='e_fd';
  select auth_id into umem from members where id='m_reg';
  update member_tickets set expire_date='2027-12-31', sessions_remaining=10, status='usable' where id='TK-19f7aa9231bf8ff';
  delete from bookings where date=D;
  -- 測試庫的場地表只有跑步機；照正式庫補上訓練架（3 台）與團課教室（1 間），一樣在回滾的交易裡
  insert into venues(id,name,capacity,categories,active,sort_order) values
    ('multi','史密斯訓練架',3,'["私人教練","體驗"]'::jsonb,true,1),
    ('group','團課教室',1,'["小班肌力"]'::jsonb,true,3)
  on conflict (id) do nothing;

  -- 小工具（都在這個回滾的交易裡）
  execute $f$create function pg_temp.st(p text) returns text language sql as
    $$select coalesce(start_time,'-')||'|'||coalesce(venue_unit,'(空)')||'|'||status::text from public.bookings where id=p$$$f$;
  execute $f$create function pg_temp.as_desk(u uuid) returns void language plpgsql as $$begin
    perform set_config('request.jwt.claim.sub',u::text,true);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated')::text,true);
    execute 'set local role authenticated'; end$$$f$;
  -- 前端 dbPut：整筆 upsert（同 id 就改）
  execute $f$create function pg_temp.put(p_id text, p_start text, p_unit text, p_note text, p_status text) returns text language plpgsql as $$
    declare b public.bookings%rowtype; e text:='ok';
    begin
      select * into b from public.bookings where id=p_id;
      begin
        insert into public.bookings(id,member_id,coach_id,category,date,start_time,duration,status,venue_unit,note,ticket_id,ticket_type_id,created_at)
        values(b.id,b.member_id,b.coach_id,b.category,b.date,p_start,b.duration,coalesce(p_status,b.status::text)::booking_status,p_unit,coalesce(p_note,b.note),b.ticket_id,b.ticket_type_id,b.created_at)
        on conflict(id) do update set start_time=excluded.start_time, venue_unit=excluded.venue_unit, note=excluded.note, status=excluded.status,
          member_id=excluded.member_id, coach_id=excluded.coach_id, category=excluded.category, duration=excluded.duration,
          ticket_id=excluded.ticket_id, ticket_type_id=excluded.ticket_type_id;
      exception when others then e:=sqlerrm; end;
      return e;
    end$$$f$;
  -- 團課拖曳：PATCH（只送有變的欄位）
  execute $f$create function pg_temp.patch(p_id text, p_start text, p_unit text) returns text language plpgsql as $$
    declare e text:='ok';
    begin
      begin update public.bookings set start_time=p_start, venue_unit=p_unit where id=p_id;
      exception when others then e:=sqlerrm; end;
      return e;
    end$$$f$;

  -- 固定占位（測試前就在的課）
  insert into bookings(id,member_id,coach_id,category,date,start_time,duration,status,venue_unit,created_at) values
    ('zzv-a',null,'e_coach','私人教練',D,'10:00',60,'booked','multi_1',now()),
    ('zzv-b',null,'e_coach','私人教練',D,'09:30',60,'booked','multi_2',now()),
    ('zzv-m',null,'e_coach','私人教練',D,'15:30',60,'booked','multi_1',now()),
    ('zzv-g',null,'e_coach','小班肌力',D,'16:00',60,'booked','group_1',now()),
    ('zzv-grp',null,'e_coach','小班肌力',D,'14:00',60,'booked','group_1',now()),
    ('zzv-h',null,'e_coach','私人教練',D,'17:00',60,'booked','multi_1',now()),
    ('zzv-i',null,'e_coach','私人教練',D,'16:30',60,'booked','multi_2',now());
  -- 舊資料（沒有台號）：要先關掉觸發器才放得進去，模擬上線前就存在的資料
  alter table bookings disable trigger trg_bookings_venue_whole_hour;
  insert into bookings(id,member_id,coach_id,category,date,start_time,duration,status,venue_unit,note,created_at) values
    ('zzv-old',null,'e_coach','私人教練',D,'20:00',60,'booked',null,'舊備註',now()),
    ('zzv-oldm','m_reg',null,'自主訓練',D,'20:00',60,'booked',null,null,now());
  alter table bookings enable trigger trg_bookings_venue_whole_hour;

  /* ═════ ① 櫃檯新增（fn_create_booking，跟前端 createBookingViaRpc 同一支）═════ */
  perform pg_temp.as_desk(ufd);
  select sessions_remaining into s0 from member_tickets where id='TEST-PT10';
  select count(*) into l0 from ticket_logs where ticket_id='TEST-PT10';
  r := fn_create_booking('m19f9471f2d33536','zz-draft-gate-target-20261201','私人教練','coaching_session',D,'13:00',60,'general','general_area',null,'TEST-PT10','zzv3-k1','multi_3');
  b1 := r->>'booking_id'; reset role;
  select sessions_remaining into s1 from member_tickets where id='TEST-PT10';
  select count(*) into l1 from ticket_logs where ticket_id='TEST-PT10';
  out := out || jsonb_build_object('e','櫃檯新增','n','整段有空的訓練架 3：成功，重新讀出來存的是 multi_3，扣 1 堂、多 1 筆扣堂紀錄',
    'pass',(r->>'ok')='true' and pg_temp.st(b1)='13:00|multi_3|booked' and s1=s0-1 and l1=l0+1,'d',jsonb_build_object('r',r,'row',pg_temp.st(b1),'s',s0||'→'||s1,'logs',l0||'→'||l1));

  for v in select unnest(array['(空)','multi','general','multi_4']) loop
    select count(*) into n0 from bookings where date=D;
    select sessions_remaining into s0 from member_tickets where id='TEST-PT10';
    select count(*) into l0 from ticket_logs where ticket_id='TEST-PT10';
    perform pg_temp.as_desk(ufd);
    r := fn_create_booking('m19f9471f2d33536','zz-draft-gate-target-20261201','私人教練','coaching_session',D,'18:00',60,'general','general_area',null,'TEST-PT10','zzv3-k-'||v,nullif(v,'(空)'));
    reset role;
    select count(*) into n1 from bookings where date=D;
    select sessions_remaining into s1 from member_tickets where id='TEST-PT10';
    select count(*) into l1 from ticket_logs where ticket_id='TEST-PT10';
    out := out || jsonb_build_object('e','櫃檯新增','n','台號送「'||v||'」：不存、不扣堂',
      'pass',(r->>'ok')='false' and r->>'error_code' ~ '^VENUE\.UNIT_(REQUIRED|INVALID)' and n1=n0 and s1=s0 and l1=l0,'d',jsonb_build_object('r',r,'rows',n0||'→'||n1,'s',s0||'→'||s1,'logs',l0||'→'||l1));
  end loop;

  select count(*) into n0 from bookings where date=D;
  select sessions_remaining into s0 from member_tickets where id='TEST-PT10';
  perform pg_temp.as_desk(ufd);
  r := fn_create_booking('m19f9471f2d33536','zz-draft-gate-target-20261201','私人教練','coaching_session',D,'10:30',60,'general','general_area',null,'TEST-PT10','zzv3-k2','multi_1');
  reset role;
  select count(*) into n1 from bookings where date=D;
  select sessions_remaining into s1 from member_tickets where id='TEST-PT10';
  out := out || jsonb_build_object('e','櫃檯新增','n','訓練架 1 只空半小時：擋下 VENUE.UNIT_BUSY，不存、不扣堂',
    'pass',(r->>'ok')='false' and r->>'error_code' like 'VENUE.UNIT_BUSY%' and n1=n0 and s1=s0,'d',jsonb_build_object('r',r,'rows',n0||'→'||n1,'s',s0||'→'||s1));

  /* ═════ ② 櫃檯改期（_admhMoveDo → dbPut 整筆回寫）═════ */
  select sessions_remaining into s0 from member_tickets where id='TEST-PT10';
  select count(*) into l0 from ticket_logs where booking_id=b1;
  perform pg_temp.as_desk(ufd); e := pg_temp.put(b1,'09:30','multi_2',null,null); reset role;
  out := out || jsonb_build_object('e','櫃檯改期','n','改到 9:30 訓練架 2（有人到 10:30）：擋下，原本 13:00 訓練架 3 不變',
    'pass',e like 'VENUE.UNIT_BUSY%' and pg_temp.st(b1)='13:00|multi_3|booked','d',jsonb_build_object('err',e,'row',pg_temp.st(b1)));
  perform pg_temp.as_desk(ufd); e := pg_temp.put(b1,'12:00',null,null,null); reset role;
  out := out || jsonb_build_object('e','櫃檯改期','n','改期時沒帶台號：擋下 VENUE.UNIT_REQUIRED，原預約不變',
    'pass',e like 'VENUE.UNIT_REQUIRED%' and pg_temp.st(b1)='13:00|multi_3|booked','d',jsonb_build_object('err',e,'row',pg_temp.st(b1)));
  perform pg_temp.as_desk(ufd); e := pg_temp.put(b1,'15:00','multi_3',null,null); reset role;
  select sessions_remaining into s1 from member_tickets where id='TEST-PT10';
  select count(*) into l1 from ticket_logs where booking_id=b1;
  out := out || jsonb_build_object('e','櫃檯改期','n','改到整段有空的 15:00 訓練架 3：成功，存的是 multi_3；整個過程堂數與這堂扣堂紀錄都沒變',
    'pass',e='ok' and pg_temp.st(b1)='15:00|multi_3|booked' and s1=s0 and l1=l0,'d',jsonb_build_object('err',e,'row',pg_temp.st(b1),'s',s0||'→'||s1,'logs',l0||'→'||l1));

  /* ═════ ③ 拖曳（一般課走 dbPut；團課走 PATCH）═════ */
  perform pg_temp.as_desk(ufd);
  r := fn_create_booking('m19f9471f2d33536','e_coach','私人教練','coaching_session',D,'19:00',60,'general','general_area',null,'TEST-PT10','zzv3-k3','multi_1');
  b3 := r->>'booking_id'; reset role;
  select sessions_remaining into s0 from member_tickets where id='TEST-PT10';
  perform pg_temp.as_desk(ufd); e := pg_temp.put(b3,'10:00','multi_1',null,null); reset role;
  out := out || jsonb_build_object('e','拖曳','n','一般課拖到 10:00 訓練架 1（有人）：擋下，原本 19:00 訓練架 1 不變',
    'pass',e like 'VENUE.UNIT_BUSY%' and pg_temp.st(b3)='19:00|multi_1|booked','d',jsonb_build_object('err',e,'row',pg_temp.st(b3)));
  perform pg_temp.as_desk(ufd); e := pg_temp.put(b3,'19:30','multi_2',null,null); reset role;
  select sessions_remaining into s1 from member_tickets where id='TEST-PT10';
  out := out || jsonb_build_object('e','拖曳','n','一般課拖到 19:30 訓練架 2：成功，存的是 multi_2，堂數不變',
    'pass',e='ok' and pg_temp.st(b3)='19:30|multi_2|booked' and s1=s0,'d',jsonb_build_object('err',e,'row',pg_temp.st(b3),'s',s0||'→'||s1));
  perform pg_temp.as_desk(ufd); e := pg_temp.patch('zzv-grp','15:30','group_1'); reset role;
  out := out || jsonb_build_object('e','拖曳','n','團課拖到 15:30 團課教室（16:00 有課，只空半小時）：擋下，原本 14:00 不變',
    'pass',e like 'VENUE.UNIT_BUSY%' and pg_temp.st('zzv-grp')='14:00|group_1|booked','d',jsonb_build_object('err',e,'row',pg_temp.st('zzv-grp')));
  perform pg_temp.as_desk(ufd); e := pg_temp.patch('zzv-grp','12:00','group'); reset role;
  out := out || jsonb_build_object('e','拖曳','n','團課拖曳只帶場地類型 group：擋下 VENUE.UNIT_INVALID，原預約不變',
    'pass',e like 'VENUE.UNIT_INVALID%' and pg_temp.st('zzv-grp')='14:00|group_1|booked','d',jsonb_build_object('err',e,'row',pg_temp.st('zzv-grp')));
  perform pg_temp.as_desk(ufd); e := pg_temp.patch('zzv-grp','12:00','group_1'); reset role;
  out := out || jsonb_build_object('e','拖曳','n','團課拖到 12:00 團課教室：成功，存的是 group_1',
    'pass',e='ok' and pg_temp.st('zzv-grp')='12:00|group_1|booked','d',jsonb_build_object('err',e,'row',pg_temp.st('zzv-grp')));

  /* ═════ ④ 櫃檯換場地（doVenueChange → dbPut，只換台號）═════ */
  select sessions_remaining into s0 from member_tickets where id='TEST-PT10';
  perform pg_temp.as_desk(ufd); e := pg_temp.put(b1,'15:00','multi_1',null,null); reset role;
  out := out || jsonb_build_object('e','櫃檯換場地','n','15:00 換到訓練架 1（15:30 有人）：擋下，原本訓練架 3 不變',
    'pass',e like 'VENUE.UNIT_BUSY%' and pg_temp.st(b1)='15:00|multi_3|booked','d',jsonb_build_object('err',e,'row',pg_temp.st(b1)));
  perform pg_temp.as_desk(ufd); e := pg_temp.put(b1,'15:00','multi',null,null); reset role;
  out := out || jsonb_build_object('e','櫃檯換場地','n','只帶場地類型 multi：擋下 VENUE.UNIT_INVALID，原本訓練架 3 不變',
    'pass',e like 'VENUE.UNIT_INVALID%' and pg_temp.st(b1)='15:00|multi_3|booked','d',jsonb_build_object('err',e,'row',pg_temp.st(b1)));
  perform pg_temp.as_desk(ufd); e := pg_temp.put(b1,'15:00','multi_2',null,null); reset role;
  select sessions_remaining into s1 from member_tickets where id='TEST-PT10';
  out := out || jsonb_build_object('e','櫃檯換場地','n','換到整段有空的訓練架 2：成功，存的是 multi_2，堂數不變',
    'pass',e='ok' and pg_temp.st(b1)='15:00|multi_2|booked' and s1=s0,'d',jsonb_build_object('err',e,'row',pg_temp.st(b1),'s',s0||'→'||s1));

  /* ═════ ⑤ 會員新增（fn_member_self_book，正式庫內容）═════ */
  perform set_config('request.jwt.claim.sub',umem::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',umem,'role','authenticated')::text,true);
  select sessions_remaining into s0 from member_tickets where id='TK-19f7aa9231bf8ff';
  execute 'set local role authenticated';
  r := fn_member_self_book(D,'11:00','TK-19f7aa9231bf8ff','treadmill_1',null,1);
  reset role; m1 := r->>'booking_id';
  select sessions_remaining into s1 from member_tickets where id='TK-19f7aa9231bf8ff';
  out := out || jsonb_build_object('e','會員新增','n','11:00 跑步機 1：成功，存的是 treadmill_1，扣 1 點',
    'pass',(r->>'ok')='true' and pg_temp.st(m1)='11:00|treadmill_1|booked' and s1=s0-1,'d',jsonb_build_object('r',r,'row',pg_temp.st(m1),'s',s0||'→'||s1));
  for v in select unnest(array['(空)','treadmill']) loop
    select count(*) into n0 from bookings where date=D;
    select sessions_remaining into s0 from member_tickets where id='TK-19f7aa9231bf8ff';
    execute 'set local role authenticated';
    r := fn_member_self_book(D,'12:00','TK-19f7aa9231bf8ff',nullif(v,'(空)'),null,1);
    reset role;
    select count(*) into n1 from bookings where date=D;
    select sessions_remaining into s1 from member_tickets where id='TK-19f7aa9231bf8ff';
    out := out || jsonb_build_object('e','會員新增','n','台號送「'||v||'」：不存、不扣點',
      'pass',(r->>'ok')='false' and r->>'error_code' ~ '^VENUE\.UNIT_(REQUIRED|INVALID)' and n1=n0 and s1=s0,'d',jsonb_build_object('r',r,'rows',n0||'→'||n1,'s',s0||'→'||s1));
  end loop;
  select count(*) into n0 from bookings where date=D;
  select sessions_remaining into s0 from member_tickets where id='TK-19f7aa9231bf8ff';
  execute 'set local role authenticated';
  r := fn_member_self_book(D,'10:30','TK-19f7aa9231bf8ff','multi_1',null,1);
  reset role;
  select count(*) into n1 from bookings where date=D;
  select sessions_remaining into s1 from member_tickets where id='TK-19f7aa9231bf8ff';
  out := out || jsonb_build_object('e','會員新增','n','訓練架 1 只空半小時：擋下，不存、不扣點',
    'pass',(r->>'ok')='false' and n1=n0 and s1=s0,'d',jsonb_build_object('r',r,'rows',n0||'→'||n1,'s',s0||'→'||s1));

  /* ═════ ⑥ 會員改期（fn_member_self_reschedule，測試庫與正式庫同內容）═════ */
  select sessions_remaining into s0 from member_tickets where id='TK-19f7aa9231bf8ff';
  execute 'set local role authenticated';
  r := fn_member_self_reschedule(m1, D, '10:30', 'multi_1');
  reset role;
  select sessions_remaining into s1 from member_tickets where id='TK-19f7aa9231bf8ff';
  out := out || jsonb_build_object('e','會員改期','n','改到 10:30 訓練架 1（有人）：擋下，原本 11:00 跑步機 1 不變、點數不變',
    'pass',(r->>'ok')='false' and pg_temp.st(m1)='11:00|treadmill_1|booked' and s1=s0,'d',jsonb_build_object('r',r,'row',pg_temp.st(m1),'s',s0||'→'||s1));
  execute 'set local role authenticated';
  r := fn_member_self_reschedule('zzv-oldm', D, '21:00', null);
  reset role;
  out := out || jsonb_build_object('e','會員改期','n','舊資料沒台號、改期也沒帶台號：擋下，原本 20:00 不變（不補號）',
    'pass',(r->>'ok')='false' and pg_temp.st('zzv-oldm')='20:00|(空)|booked','d',jsonb_build_object('r',r,'row',pg_temp.st('zzv-oldm')));
  execute 'set local role authenticated';
  r := fn_member_self_reschedule(m1, D, '12:00', 'treadmill_2');
  reset role;
  select sessions_remaining into s1 from member_tickets where id='TK-19f7aa9231bf8ff';
  out := out || jsonb_build_object('e','會員改期','n','改到 12:00 跑步機 2：成功，存的是 treadmill_2，點數不變',
    'pass',(r->>'ok')='true' and pg_temp.st(m1)='12:00|treadmill_2|booked' and s1=s0,'d',jsonb_build_object('r',r,'row',pg_temp.st(m1),'s',s0||'→'||s1));

  /* ═════ ⑦ 會員換場地（fn_member_self_venue，正式庫內容）：17:00 跑步機兩人（第 2 台是同行）═════ */
  execute 'set local role authenticated';
  r := fn_member_self_book(D,'17:00','TK-19f7aa9231bf8ff','treadmill_1',null,2);
  reset role; m7 := r->>'booking_id';
  select id into sib7 from bookings where sibling_of=m7;
  select sessions_remaining into s0 from member_tickets where id='TK-19f7aa9231bf8ff';
  out := out || jsonb_build_object('e','會員換場地','n','（準備）17:00 跑步機兩人：主卡 treadmill_1、同行 treadmill_2',
    'pass',(r->>'ok')='true' and pg_temp.st(m7)='17:00|treadmill_1|booked' and pg_temp.st(sib7)='17:00|treadmill_2|booked','d',jsonb_build_object('r',r,'main',pg_temp.st(m7),'sib',pg_temp.st(sib7)));
  foreach v in array array['multi_1','multi_2','multi'] loop
    execute 'set local role authenticated';
    r := fn_member_self_venue(m7, v, 1);
    reset role;
    select sessions_remaining into s1 from member_tickets where id='TK-19f7aa9231bf8ff';
    out := out || jsonb_build_object('e','會員換場地','n','換到「'||v||'」'||case v when 'multi_1' then '（17:00 有人）' when 'multi_2' then '（16:30 起有人，只空半小時）' else '（只有場地類型）' end
      ||'：擋下，主卡仍是跑步機 1、同行跑步機 2 沒被取消、點數不變',
      'pass',(r->>'ok')='false' and pg_temp.st(m7)='17:00|treadmill_1|booked' and pg_temp.st(sib7)='17:00|treadmill_2|booked' and s1=s0,
      'd',jsonb_build_object('r',r,'main',pg_temp.st(m7),'sib',pg_temp.st(sib7),'s',s0||'→'||s1));
  end loop;
  execute 'set local role authenticated';
  r := fn_member_self_venue(m7, 'multi_3', 1);
  reset role;
  select sessions_remaining into s1 from member_tickets where id='TK-19f7aa9231bf8ff';
  out := out || jsonb_build_object('e','會員換場地','n','換到整段有空的訓練架 3：成功，存的是 multi_3；同行跑步機照原設計收掉，點數不變',
    'pass',(r->>'ok')='true' and pg_temp.st(m7)='17:00|multi_3|booked' and pg_temp.st(sib7)='17:00|treadmill_2|cancelled' and s1=s0,
    'd',jsonb_build_object('r',r,'main',pg_temp.st(m7),'sib',pg_temp.st(sib7),'s',s0||'→'||s1));

  /* ═════ 舊資料沒台號：不動時段或場地的操作照常，不補號 ═════ */
  perform pg_temp.as_desk(ufd); e := pg_temp.put('zzv-old','20:00',null,'改備註',null); reset role;
  out := out || jsonb_build_object('e','舊資料','n','沒台號的舊課只改備註（dbPut 整筆回寫）：照常存，台號維持空的（顯示場地未記錄）',
    'pass',e='ok' and pg_temp.st('zzv-old')='20:00|(空)|booked' and (select note from bookings where id='zzv-old')='改備註','d',jsonb_build_object('err',e,'row',pg_temp.st('zzv-old')));
  perform pg_temp.as_desk(ufd); e := pg_temp.put('zzv-old','20:00',null,null,'checked_in'); reset role;
  out := out || jsonb_build_object('e','舊資料','n','沒台號的舊課簽到：照常',
    'pass',e='ok' and pg_temp.st('zzv-old')='20:00|(空)|checked_in','d',jsonb_build_object('err',e,'row',pg_temp.st('zzv-old')));
  perform pg_temp.as_desk(ufd); e := pg_temp.put('zzv-old','21:00',null,null,'booked'); reset role;
  out := out || jsonb_build_object('e','舊資料','n','沒台號的舊課改時間但沒配台號：擋下，原本 20:00 不變',
    'pass',e like 'VENUE.UNIT_REQUIRED%' and pg_temp.st('zzv-old')='20:00|(空)|checked_in','d',jsonb_build_object('err',e,'row',pg_temp.st('zzv-old')));

  /* ═════ 未到課釋出、取消不占、同一天有交易鎖 ═════ */
  update bookings set no_show=true where id='zzv-a';
  perform pg_temp.as_desk(ufd); e := pg_temp.put(b3,'10:00','multi_1',null,null); reset role;
  out := out || jsonb_build_object('e','其他','n','標了未到課的那台可以再排（一般課拖到 10:00 訓練架 1）','pass',e='ok','d',e);
  select count(*) into n1 from pg_locks where locktype='advisory' and pid=pg_backend_pid() and granted;
  out := out || jsonb_build_object('e','其他','n','寫入時拿了這一天的交易鎖','pass',n1>=1,'d',n1);

  raise exception 'RESULT %', out;
end $t$;
