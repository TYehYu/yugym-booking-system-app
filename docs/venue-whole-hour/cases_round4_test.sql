-- 只給測試庫：PR #7 第四輪回歸測試——同一台寫法不一樣，也要當成同一台。先套 sync_round4_test.sql。
-- 整個區塊最後故意丟出例外，測試資料全部回滾。櫃檯寫入用登入員工身分、會員用登入會員身分（同 cases_round3_test.sql）。
do $t$
declare
  D date := '2027-01-15';
  out jsonb := '[]';
  r jsonb; e text; n0 int; n1 int; s0 int; s1 int; bid text;
  ufd uuid; umem uuid;
begin
  if (select md5(system_identifier::text) from pg_control_system())<>'dd3f15b319b142c234259b5746560bc2' then raise exception 'TEST_ONLY'; end if;
  select auth_id into ufd from employees where id='e_fd';
  select auth_id into umem from members where id='m_reg';
  update member_tickets set expire_date='2027-12-31', sessions_remaining=10 where id='TK-19f7aa9231bf8ff';
  delete from bookings where date=D;
  insert into venues(id,name,capacity,categories,active,sort_order) values
    ('multi','史密斯訓練架',3,'["私人教練","體驗"]'::jsonb,true,1),
    ('group','團課教室',1,'["小班肌力"]'::jsonb,true,3)
  on conflict (id) do nothing;

  execute $f$create function pg_temp.u(p text) returns text language sql as $$select coalesce(venue_unit,'(空)') from public.bookings where id=p$$$f$;
  execute $f$create function pg_temp.as_desk(u uuid) returns void language plpgsql as $$begin
    perform set_config('request.jwt.claim.sub',u::text,true);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated')::text,true);
    execute 'set local role authenticated'; end$$$f$;
  execute $f$create function pg_temp.ins(p_id text, p_start text, p_unit text) returns text language plpgsql as $$
    declare e text:='ok';
    begin
      begin insert into public.bookings(id,coach_id,category,date,start_time,duration,status,venue_unit,created_at)
            values(p_id,'e_coach','私人教練','2027-01-15',p_start,60,'booked',p_unit,now());
      exception when others then e:=sqlerrm; end;
      return e;
    end$$$f$;
  execute $f$create function pg_temp.put(p_id text, p_start text, p_unit text, p_note text) returns text language plpgsql as $$
    declare b public.bookings%rowtype; e text:='ok';
    begin
      select * into b from public.bookings where id=p_id;
      begin
        insert into public.bookings(id,member_id,coach_id,category,date,start_time,duration,status,venue_unit,note,created_at)
        values(b.id,b.member_id,b.coach_id,b.category,b.date,p_start,b.duration,b.status,p_unit,coalesce(p_note,b.note),b.created_at)
        on conflict(id) do update set start_time=excluded.start_time, venue_unit=excluded.venue_unit, note=excluded.note;
      exception when others then e:=sqlerrm; end;
      return e;
    end$$$f$;

  -- 舊資料：寫法不一致（關掉觸發器才放得進去，模擬上線前就存在的資料）
  alter table bookings disable trigger trg_bookings_venue_whole_hour;
  insert into bookings(id,coach_id,category,date,start_time,duration,status,venue_unit,note,created_at) values
    ('zz4-a','e_coach','私人教練',D,'10:00',60,'booked','Multi_2','舊備註',now()),
    ('zz4-b','e_coach','私人教練',D,'10:00',60,'booked',' multi_3 ',null,now()),
    ('zz4-c','e_coach','私人教練',D,'12:00',60,'booked','MULTI 1',null,now()),
    ('zz4-d','e_coach','私人教練',D,'10:30',60,'booked','multi_2',null,now()),   -- 跟 zz4-a 已經撞號（舊資料）
    ('zz4-e','e_coach','私人教練',D,'14:00',60,'booked','multi',null,now());     -- 只寫場地類型的舊資料
  alter table bookings enable trigger trg_bookings_venue_whole_hour;

  -- ① 櫃檯 dbPut 新增 multi_2 10:30：舊資料寫成 'Multi_2'（10:00）→ 同一台，擋下
  perform pg_temp.as_desk(ufd); e := pg_temp.ins('zz4-n1','10:30','multi_2'); reset role;
  out := out || jsonb_build_object('n','新增 multi_2 10:30，舊資料寫成「Multi_2」10:00：當成同一台，擋下','pass',e like 'VENUE.UNIT_BUSY%','d',e);

  -- ② 櫃檯 RPC 新增 multi_3 10:00：舊資料寫成「 multi_3 」（前後空白）→ 擋下、不扣堂
  select sessions_remaining into s0 from member_tickets where id='TEST-PT10';
  select count(*) into n0 from bookings where date=D;
  perform pg_temp.as_desk(ufd);
  r := fn_create_booking('m19f9471f2d33536','zz-draft-gate-target-20261201','私人教練','coaching_session',D,'10:00',60,'general','general_area',null,'TEST-PT10','zz4-k1','multi_3');
  reset role;
  select sessions_remaining into s1 from member_tickets where id='TEST-PT10';
  select count(*) into n1 from bookings where date=D;
  out := out || jsonb_build_object('n','櫃檯新增 multi_3 10:00，舊資料寫成「 multi_3 」：擋下，不存、不扣堂','pass',(r->>'ok')='false' and r->>'error_code' like 'VENUE.UNIT_BUSY%' and s1=s0 and n1=n0,'d',jsonb_build_object('r',r,'s',s0||'→'||s1,'rows',n0||'→'||n1));

  -- ③ 會員自助 multi_1 12:00：舊資料寫成「MULTI 1」。函式自己的檢查是原文字比對會放過，靠觸發器擋下；不扣點
  perform set_config('request.jwt.claim.sub',umem::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',umem,'role','authenticated')::text,true);
  select sessions_remaining into s0 from member_tickets where id='TK-19f7aa9231bf8ff';
  select count(*) into n0 from bookings where date=D;
  execute 'set local role authenticated';
  r := fn_member_self_book(D,'12:00','TK-19f7aa9231bf8ff','multi_1',null,1);
  reset role;
  select sessions_remaining into s1 from member_tickets where id='TK-19f7aa9231bf8ff';
  select count(*) into n1 from bookings where date=D;
  out := out || jsonb_build_object('n','會員自助 multi_1 12:00，舊資料寫成「MULTI 1」：觸發器擋下，不存、不扣點','pass',(r->>'ok')='false' and r->>'error_code' like 'VENUE.UNIT_BUSY%' and s1=s0 and n1=n0,'d',jsonb_build_object('r',r,'s',s0||'→'||s1,'rows',n0||'→'||n1));

  -- ④ 送進來的寫法不一致：存成統一寫法
  perform pg_temp.as_desk(ufd); e := pg_temp.ins('zz4-n2','16:00','MULTI-1'); reset role;
  out := out || jsonb_build_object('n','新增時台號寫「MULTI-1」：存成 multi_1','pass',e='ok' and pg_temp.u('zz4-n2')='multi_1','d',jsonb_build_object('err',e,'unit',pg_temp.u('zz4-n2')));
  perform pg_temp.as_desk(ufd); e := pg_temp.ins('zz4-n3','16:30','multi 1'); reset role;
  out := out || jsonb_build_object('n','再新增「multi 1」16:30（跟上一筆同一台、只空半小時）：擋下','pass',e like 'VENUE.UNIT_BUSY%','d',e);
  perform pg_temp.as_desk(ufd); e := pg_temp.ins('zz4-n4','17:00','multi_02'); reset role;
  out := out || jsonb_build_object('n','新增時台號寫「multi_02」：存成 multi_2','pass',e='ok' and pg_temp.u('zz4-n4')='multi_2','d',jsonb_build_object('err',e,'unit',pg_temp.u('zz4-n4')));
  perform pg_temp.as_desk(ufd); e := pg_temp.ins('zz4-n5','18:00','multi 4'); reset role;
  out := out || jsonb_build_object('n','「multi 4」整理後是 multi_4（超過 3 台）：擋下 VENUE.UNIT_INVALID','pass',e like 'VENUE.UNIT_INVALID:multi_4%','d',e);

  -- ⑤ 改期、換場地用不同寫法撞到別人：擋下，原預約不變
  perform pg_temp.as_desk(ufd); e := pg_temp.put('zz4-n4','12:30','Multi_1',null); reset role;
  out := out || jsonb_build_object('n','改期到 12:30 寫「Multi_1」（舊資料「MULTI 1」12:00 占著）：擋下，原本 17:00 multi_2 不變','pass',e like 'VENUE.UNIT_BUSY%' and pg_temp.u('zz4-n4')='multi_2' and (select start_time from bookings where id='zz4-n4')='17:00','d',e);
  perform pg_temp.as_desk(ufd); e := pg_temp.put('zz4-n4','17:00','  MULTI_1  ',null); reset role;
  out := out || jsonb_build_object('n','換場地寫「  MULTI_1  」（16:00 那筆 multi_1 到 17:00，前後相接不算撞）：成功，存成 multi_1','pass',e='ok' and pg_temp.u('zz4-n4')='multi_1','d',jsonb_build_object('err',e,'unit',pg_temp.u('zz4-n4')));

  -- ⑥ 舊資料只是寫法不同、沒改時段或場地：照常（不當成換場地），存成統一寫法
  perform pg_temp.as_desk(ufd); e := pg_temp.put('zz4-a','10:00','Multi_2','改備註'); reset role;
  out := out || jsonb_build_object('n','已撞號的舊資料「Multi_2」只改備註：照常存，台號整理成 multi_2，不會因為寫法變了被當成換場地而擋下','pass',e='ok' and pg_temp.u('zz4-a')='multi_2','d',jsonb_build_object('err',e,'unit',pg_temp.u('zz4-a')));

  -- ⑦ 只寫場地類型的舊資料：不知道是哪一台，不擋任何一台、也不補號（正式庫只有過去的日期有這種資料）
  perform pg_temp.as_desk(ufd); e := pg_temp.ins('zz4-n6','14:00','multi_1'); reset role;
  out := out || jsonb_build_object('n','14:00 有一筆只寫「multi」的舊資料：新增 multi_1 照常成功（不知道是哪一台，不猜）','pass',e='ok','d',e);
  out := out || jsonb_build_object('n','只寫「multi」的舊資料本身不被改號','pass',pg_temp.u('zz4-e')='multi','d',pg_temp.u('zz4-e'));

  raise exception 'RESULT %', out;
end $t$;
