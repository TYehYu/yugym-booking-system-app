-- 教練共用防衝堂：Dot 第 3 點隔離驗收（測試庫，2026-12-22）。整個 DO 最後故意丟出例外，觸發器、正式庫守門的複本與測試資料全部回滾，測試庫不留任何東西。
-- 只能在測試庫 yugym-sprint3-test 跑（先比對 system_identifier，跟 PR #7 測試腳本同一個識別碼）。
-- 身分：desk＝櫃檯 zz-ui-desk-20261203（authenticated＋RLS，跟前端 dbPut／PATCH 一樣）；coach＝e_coach；pg＝後端。
-- 不用 PR #7 真機點驗的兩個測試帳號、也不用 12/29，避免碰到點驗紀錄。
do $do$
declare
  r text := ''; n int := 0; f int := 0; v text;
  D date := '2027-03-15';
  udesk text; ucoach text;
begin
  if (select md5(system_identifier::text) from pg_control_system())<>'dd3f15b319b142c234259b5746560bc2' then raise exception 'TEST_ONLY'; end if;
  select auth_id::text into udesk from employees where id='zz-ui-desk-20261203';
  select auth_id::text into ucoach from employees where id='e_coach';
  if exists(select 1 from bookings where date=D) then raise exception 'D not empty'; end if;
  -- 候選觸發器（同 docs/migrations/20261222_coach_conflict_guard.sql）
  execute $mig0$create or replace function public.fn_bookings_coach_conflict()
returns trigger
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $fn$
declare
  v_old       public.bookings%rowtype;
  v_coach     text;
  v_old_coach text;
  v_ns        int;
  v_ne        int;
  v_hit       text;
  v_today     date := (now() at time zone 'Asia/Taipei')::date;
begin
  if new.status::text = 'cancelled' or new.sibling_of is not null then
    return new;
  end if;
  v_coach := coalesce(nullif(btrim(new.substitute_coach_id),''), nullif(btrim(new.coach_id),''));
  if v_coach is null then
    return new;
  end if;

  if tg_op = 'UPDATE' then
    v_old := old;
  else
    select * into v_old from public.bookings where id = new.id;   -- dbPut 是 upsert：同 id 已存在就當成修改
  end if;
  v_old_coach := coalesce(nullif(btrim(v_old.substitute_coach_id),''), nullif(btrim(v_old.coach_id),''));

  if v_old.id is not null
     and v_old.status::text <> 'cancelled'
     and v_old.date is not distinct from new.date
     and v_old.start_time is not distinct from new.start_time
     and coalesce(v_old.duration,60) = coalesce(new.duration,60)
     and v_old_coach is not distinct from v_coach then
    return new;   -- 沒動到時段、也沒換實際授課教練（簽到、備註、名單、綁票、標未到課、換主責但代課照舊）
  end if;

  perform pg_advisory_xact_lock(hashtextextended('venue-unit-day:'||new.date::text, 0));

  v_ns := split_part(new.start_time,':',1)::int*60 + split_part(new.start_time,':',2)::int;
  v_ne := v_ns + coalesce(new.duration,60);
  select b.id into v_hit
    from public.bookings b
   where b.date = new.date
     and b.id <> new.id
     and b.status::text <> 'cancelled'
     and b.sibling_of is null
     and coalesce(nullif(btrim(b.substitute_coach_id),''), nullif(btrim(b.coach_id),'')) = v_coach
     and not (coalesce(b.pending_contract,false) and b.ticket_id is null and b.contract_id is null
              and b.member_id is not null and b.date < v_today)
     and (split_part(b.start_time,':',1)::int*60 + split_part(b.start_time,':',2)::int) < v_ne
     and (split_part(b.start_time,':',1)::int*60 + split_part(b.start_time,':',2)::int) + coalesce(b.duration,60) > v_ns
   limit 1;
  if v_hit is not null then
    raise exception 'BOOKING.TIME_CONFLICT' using errcode = 'P0001', detail = 'coach_conflict_with:'||v_hit;
  end if;
  return new;
end
$fn$$mig0$;
  execute $mig1$revoke all on function public.fn_bookings_coach_conflict() from public, anon, authenticated$mig1$;
  execute $mig2$drop trigger if exists trg_bookings_coach_conflict on public.bookings$mig2$;
  execute $mig3$create trigger trg_bookings_coach_conflict
  before insert or update on public.bookings
  for each row execute function public.fn_bookings_coach_conflict()$mig3$;
  -- 正式庫團課改期守門的複本（12/22 只讀抄自正式庫 fn_group_time_legacy_guard／fn_group_time_pause；測試庫沒有這欄與這兩支）
  alter table public.bookings add column if not exists group_time_revision int not null default 0;
  execute $g1$create function public.fn_group_time_legacy_guard() returns trigger language plpgsql as $b$
begin
  if (old.category::text is not distinct from '小班肌力' or new.category::text is not distinct from '小班肌力')
     and (new.date is distinct from old.date or new.start_time is distinct from old.start_time) then
    if new.group_time_revision is distinct from old.group_time_revision + 1 then
      raise exception using errcode='P0001', message='GROUP_TIME.REFRESH_REQUIRED';
    end if;
  else
    new.group_time_revision := old.group_time_revision;
  end if;
  return new;
end;$b$$g1$;
  execute $g2$create trigger trg_group_time_legacy_guard before update on public.bookings for each row execute function public.fn_group_time_legacy_guard()$g2$;
  execute $g3$create function public.fn_group_time_pause() returns trigger language plpgsql as $b$
begin
  if (old.category::text is not distinct from '小班肌力' or new.category::text is not distinct from '小班肌力')
     and (old.date is distinct from new.date or old.start_time is distinct from new.start_time) then
    raise exception using errcode='P0001', message='GROUP_TIME.PAUSED';
  end if;
  return new;
end;$b$$g3$;

  create temp table base(k text, n int) on commit drop;
  insert into base values ('logs',(select count(*) from ticket_logs where ticket_id='TEST-PT10')),('cand',(select count(*) from _vwh_rd_candidates));
  grant select on base to authenticated;
  update member_tickets set sessions_remaining=6, status='usable' where id='TEST-PT10';

  create or replace function pg_temp.t(p_sql text, p_want text, p_as text, p_uid text) returns text language plpgsql as $t$
  declare got text; j jsonb;
  begin
    begin
      if p_as<>'pg' then
        perform set_config('request.jwt.claim.sub',p_uid,true);
        perform set_config('request.jwt.claims',jsonb_build_object('sub',p_uid,'role','authenticated')::text,true);
        execute 'set local role authenticated';
      end if;
      if lower(ltrim(p_sql)) like 'select%' or lower(ltrim(p_sql)) like 'with%' then
        execute p_sql into j;
        got := case when j is null then 'ok' when (j->>'ok')::boolean then 'ok' else coalesce(j->>'error_code','not ok') end;
      else
        execute p_sql; got := 'ok';
      end if;
      execute 'reset role';
    exception when others then got := sqlerrm; end;
    perform set_config('request.jwt.claims','',true); perform set_config('request.jwt.claim.sub','',true);
    return case when (p_want='ok' and got='ok') or (p_want<>'ok' and got like p_want||'%') then 'PASS' else 'FAIL('||got||')' end;
  end $t$;

  -- 固定資料
  insert into bookings(id,coach_id,category,date,start_time,duration,status,venue_unit) values
   ('cct2-A1','e_c2','私人教練',D,'10:00',60,'booked','multi_1'),
   ('cct2-X1','e_c3','私人教練',D,'10:00',60,'booked','multi_3'),
   ('cct2-X2','e_c3','私人教練',D,'13:00',60,'booked','multi_2'),
   ('cct2-Y1','e_c2','私人教練',D,'17:00',60,'booked','multi_1'),
   ('cct2-G1','e_c4','小班肌力',D,'14:00',60,'booked','group_1');
  update bookings set status='no_show' where id='cct2-A1';
  set local session_replication_role = replica;   -- 只用來放「觸發器上線前就存在」的舊資料與卡位
  insert into bookings(id,coach_id,category,date,start_time,duration,status,venue_unit,pending_contract,member_id) values
   ('cct2-H1','e_c4','私人教練',D,'16:00',60,'booked','multi_1',true,'m19f9471f2d33536'),
   ('cct2-H2','e_c4','私人教練','2026-12-01','10:00',60,'booked','multi_1',true,'m19f9471f2d33536');
  insert into bookings(id,coach_id,category,date,start_time,duration,status,venue_unit) values
   ('cct2-L1','e_c4','私人教練',D,'20:00',60,'booked','multi_1'),('cct2-L2','e_c4','私人教練',D,'20:30',60,'booked','multi_2');
  set local session_replication_role = origin;

  for v in select unnest(array[
    'S1a RPC 未到課仍占 擋下||desk||select fn_create_booking(''m19f9471f2d33536'',''e_c2'',''私人教練'',''coaching_session'',''2027-03-15'',''10:30'',60,''general'',''general_area'',null,''TEST-PT10'',''cct2-rpc-1'',''multi_2'')||BOOKING.TIME_CONFLICT',
    'S1b 擋下後票券扣堂紀錄預約都沒變||pg||select case when (select sessions_remaining from member_tickets where id=''TEST-PT10'')=6 and (select count(*) from ticket_logs where ticket_id=''TEST-PT10'')=(select n from pg_temp.base where k=''logs'') and not exists(select 1 from bookings where idempotency_key=''cct2-rpc-1'') then ''{"ok":true}''::jsonb else jsonb_build_object(''ok'',false,''error_code'',''tickets changed'') end||ok',
    'S2a RPC 有空 成功||desk||select fn_create_booking(''m19f9471f2d33536'',''e_c2'',''私人教練'',''coaching_session'',''2027-03-15'',''12:00'',60,''general'',''general_area'',null,''TEST-PT10'',''cct2-rpc-2'',''multi_2'')||ok',
    'S2b 成功照原規則扣 1 堂||pg||select case when (select sessions_remaining from member_tickets where id=''TEST-PT10'')=5 and (select count(*) from ticket_logs where ticket_id=''TEST-PT10'')=(select n from pg_temp.base where k=''logs'')+1 then ''{"ok":true}''::jsonb else jsonb_build_object(''ok'',false,''error_code'',''deduct mismatch'') end||ok',
    'S3a 櫃檯 PATCH 換主責撞未到課 擋下||desk||update bookings set coach_id=''e_c2'' where id=''cct2-X1''||BOOKING.TIME_CONFLICT',
    'S3b 擋下後主責沒變||pg||select case when (select coach_id from bookings where id=''cct2-X1'')=''e_c3'' then ''{"ok":true}''::jsonb else ''{"ok":false,"error_code":"coach changed"}''::jsonb end||ok',
    'S3c 帶條件 PATCH 條件不符 0 筆||desk||with u as (update bookings set coach_id=''e_c4'' where id=''cct2-X1'' and coach_id=''e_cX'' returning 1) select jsonb_build_object(''ok'',(select count(*) from u)=0)||ok',
    'S4 櫃檯 upsert 改期撞課 擋下||desk||insert into bookings(id,coach_id,category,date,start_time,duration,venue_unit) values(''cct2-X2'',''e_c3'',''私人教練'',''2027-03-15'',''10:30'',60,''multi_2'') on conflict(id) do update set start_time=excluded.start_time||BOOKING.TIME_CONFLICT',
    'S5a 櫃檯取消||desk||update bookings set status=''cancelled'' where id=''cct2-X1''||ok',
    'S5b 取消後可排||desk||insert into bookings(id,coach_id,category,date,start_time,duration,venue_unit) values(''cct2-X3'',''e_c3'',''私人教練'',''2027-03-15'',''10:00'',60,''multi_3'')||ok',
    'S5c 櫃檯恢復撞課 擋下||desk||update bookings set status=''booked'' where id=''cct2-X1''||BOOKING.TIME_CONFLICT',
    'S6a 教練本人排 15:00||coach||insert into bookings(id,coach_id,category,date,start_time,duration,venue_unit) values(''cct2-C1'',''e_coach'',''私人教練'',''2027-03-15'',''15:00'',60,''multi_1'')||ok',
    'S6b 教練本人再排 15:30 擋下||coach||insert into bookings(id,coach_id,category,date,start_time,duration,venue_unit) values(''cct2-C2'',''e_coach'',''私人教練'',''2027-03-15'',''15:30'',60,''multi_2'')||BOOKING.TIME_CONFLICT',
    'S7 同行第 2 台不檢查||pg||insert into bookings(id,coach_id,category,date,start_time,duration,venue_unit,sibling_of) values(''cct2-S1'',''e_coach'',''自主訓練'',''2027-03-15'',''15:00'',60,''treadmill_1'',''cct2-C1'')||ok',
    'S8 未過期卡位占教練||pg||insert into bookings(id,coach_id,category,date,start_time,duration,venue_unit) values(''cct2-H1x'',''e_c4'',''私人教練'',''2027-03-15'',''16:00'',60,''multi_2'')||BOOKING.TIME_CONFLICT',
    'S9 過期卡位不占||pg||insert into bookings(id,coach_id,category,date,start_time,duration,venue_unit) values(''cct2-H2x'',''e_c4'',''私人教練'',''2026-12-01'',''10:00'',60,''multi_2'')||ok',
    'S10a 教練有空場地沒空 場地擋||desk||insert into bookings(id,coach_id,category,date,start_time,duration,venue_unit) values(''cct2-V1'',''e_c4'',''私人教練'',''2027-03-15'',''10:00'',60,''multi_3'')||VENUE.UNIT_BUSY',
    'S10b 場地有空教練沒空 教練擋||desk||insert into bookings(id,coach_id,category,date,start_time,duration,venue_unit) values(''cct2-V2'',''e_c3'',''私人教練'',''2027-03-15'',''10:00'',60,''treadmill_2'')||BOOKING.TIME_CONFLICT',
    'S10c 兩個都沒空 整筆不寫||desk||insert into bookings(id,coach_id,category,date,start_time,duration,venue_unit) values(''cct2-V3'',''e_c3'',''私人教練'',''2027-03-15'',''10:00'',60,''multi_3'')||BOOKING.TIME_CONFLICT',
    'S11a 團課守門下只換主責 可換||desk||update bookings set coach_id=''e_c2'' where id=''cct2-G1''||ok',
    'S11b 換主責沒動版本||pg||select jsonb_build_object(''ok'',(select group_time_revision from bookings where id=''cct2-G1'')=0)||ok',
    'S11c 團課改時間沒帶版本 守門擋||desk||update bookings set start_time=''15:00'' where id=''cct2-G1''||GROUP_TIME.REFRESH_REQUIRED',
    'S11d 團課改時間帶版本撞課 教練擋||desk||update bookings set start_time=''17:00'', group_time_revision=1 where id=''cct2-G1''||BOOKING.TIME_CONFLICT',
    'S11e 團課改時間帶版本有空 可改||desk||update bookings set start_time=''18:00'', group_time_revision=1 where id=''cct2-G1''||ok',
    'S12a 暫停時改時間 暫停先擋||desk||update bookings set start_time=''19:00'', group_time_revision=2 where id=''cct2-G1''||GROUP_TIME.PAUSED',
    'S12b 暫停時只換主責照常||desk||update bookings set coach_id=''e_c3'' where id=''cct2-G1''||ok',
    'S13a 舊撞課櫃檯簽到照常||desk||update bookings set status=''checked_in'' where id=''cct2-L2''||ok',
    'S13b 票券仍 5 堂||pg||select jsonb_build_object(''ok'',(select sessions_remaining from member_tickets where id=''TEST-PT10'')=5)||ok',
    'S13c PR7 點驗紀錄沒被寫||pg||select jsonb_build_object(''ok'',(select count(*) from _vwh_rd_candidates)=(select n from pg_temp.base where k=''cand''))||ok',
    'S14a 跑退回檔||pg||drop trigger if exists trg_bookings_coach_conflict on public.bookings ; drop function if exists public.fn_bookings_coach_conflict()||ok',
    'S14b 退回後規則消失||pg||insert into bookings(id,coach_id,category,date,start_time,duration,venue_unit) values(''cct2-R1'',''e_c3'',''私人教練'',''2027-03-15'',''10:00'',60,''treadmill_2'')||ok',
    'S14c 退回後 PR7 觸發器還在||pg||select jsonb_build_object(''ok'',(select count(*) from pg_trigger where tgname=''trg_bookings_venue_whole_hour'')=1 and (select count(*) from pg_trigger where tgname=''trg_bookings_coach_conflict'')=0)||ok'
  ]) loop
    if split_part(v,'||',1) like 'S12a%' then
      execute 'create trigger trg_00_group_time_pause before update of date, start_time on public.bookings for each row execute function public.fn_group_time_pause()';
    end if;
    if split_part(v,'||',1) like 'S13a%' then
      execute 'drop trigger trg_00_group_time_pause on public.bookings';
    end if;
    n := n+1;
    declare res text := pg_temp.t(split_part(v,'||',3), split_part(v,'||',4), split_part(v,'||',2),
                                  case split_part(v,'||',2) when 'desk' then udesk when 'coach' then ucoach else '' end);
    begin
      if res<>'PASS' then f := f+1; end if;
      r := r || chr(10) || res || '  ' || split_part(v,'||',1);
    end;
  end loop;
  raise exception 'RESULT % / % passed (rolled back)%', n-f, n, r;
end
$do$;
