-- 教練共用防衝堂：測試庫驗證（候選，2026-12-22）。整個 DO 最後故意丟出例外，觸發器與測試資料全部回滾，測試庫不留任何東西。
-- 只能在測試庫 yugym-sprint3-test 跑（下面第一段會檢查；正式庫會直接停）。
do $do$
declare
  r text := '';
  n int := 0; f int := 0;
  v text;
  d date := date '2027-03-15';
  ca text; cb text; cc text; cd text;
begin
  -- 正式庫的 fn_create_booking 放在 hr08_priv，測試庫放在 public：看到 hr08_priv 那一支就停（同 PR #7 測試腳本的做法）
  if exists (select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
              where n.nspname='hr08_priv' and p.proname='fn_create_booking') then
    raise exception 'STOP: 這看起來是正式庫，這支只能在測試庫跑';
  end if;
  -- 安裝候選觸發器（同 docs/migrations/20261222_coach_conflict_guard.sql）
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
  create or replace function pg_temp.t(p_sql text, p_want text) returns text language plpgsql as $t$
  declare got text;
  begin
    begin execute p_sql; got := 'ok';
    exception when others then got := sqlerrm; end;
    return case when (p_want='ok' and got='ok') or (p_want<>'ok' and got like p_want||'%') then 'PASS' else 'FAIL('||got||')' end;
  end $t$;

  -- 教練用測試庫現有的四位員工（bookings.coach_id 有外鍵）；寫進去的課全部回滾
  select (array_agg(id order by id))[1],(array_agg(id order by id))[2],(array_agg(id order by id))[3],(array_agg(id order by id))[4]
    into ca,cb,cc,cd from (select id from employees order by id limit 4) e;
  -- 基本資料：教練 CA 10:00 訓練架 1、14:00、15:00 各一堂
  insert into bookings(id,coach_id,category,date,start_time,duration,status,venue_unit) values
   ('CCT-A1',ca,'私人教練',d,'10:00',60,'booked','multi_1'),
   ('CCT-A2',ca,'私人教練',d,'14:00',60,'booked','multi_1'),
   ('CCT-A3',ca,'私人教練',d,'15:00',60,'booked','multi_1');

  for v in select unnest(array[
    -- 名稱 || SQL || 期待
    '01 不同場地也算撞：CA 10:30 訓練架 2||insert into bookings(id,coach_id,category,date,start_time,duration,venue_unit) values(''CCT-X1'',''T_CA'',''私人教練'',date ''2027-03-15'',''10:30'',60,''multi_2'')||BOOKING.TIME_CONFLICT',
    '02 相鄰不撞：CA 11:00||insert into bookings(id,coach_id,category,date,start_time,duration,venue_unit) values(''CCT-X2'',''T_CA'',''私人教練'',date ''2027-03-15'',''11:00'',60,''multi_2'')||ok',
    '03 相鄰不撞：CA 09:00||insert into bookings(id,coach_id,category,date,start_time,duration,venue_unit) values(''CCT-X3'',''T_CA'',''私人教練'',date ''2027-03-15'',''09:00'',60,''multi_2'')||ok',
    '04 一般課對團課：CA 10:00 團課教室||insert into bookings(id,coach_id,category,date,start_time,duration,venue_unit) values(''CCT-X4'',''T_CA'',''小班肌力'',date ''2027-03-15'',''10:00'',60,''group_1'')||BOOKING.TIME_CONFLICT',
    '05 代課算代課教練：主責 CB、代課 CA 10:00||insert into bookings(id,coach_id,substitute_coach_id,category,date,start_time,duration,venue_unit) values(''CCT-X5'',''T_CB'',''T_CA'',''私人教練'',date ''2027-03-15'',''10:00'',60,''multi_2'')||BOOKING.TIME_CONFLICT',
    '06 主責有代課＝主責那時段沒被占：主責 CA、代課 CB 10:00||insert into bookings(id,coach_id,substitute_coach_id,category,date,start_time,duration,venue_unit) values(''CCT-X6'',''T_CA'',''T_CB'',''私人教練'',date ''2027-03-15'',''10:00'',60,''multi_2'')||ok',
    '07 取消代課→課回到主責 CA（10:00 已有 A1）擋下||update bookings set substitute_coach_id=null where id=''CCT-X6''||BOOKING.TIME_CONFLICT',
    '08 改成別的代課 CC（實際教練換人、CC 有空）||update bookings set substitute_coach_id=''T_CC'' where id=''CCT-X6''||ok',
    '09 改代課成 CA 擋下||update bookings set substitute_coach_id=''T_CA'' where id=''CCT-X6''||BOOKING.TIME_CONFLICT',
    '10 改期撞課：X2 11:00→10:30||update bookings set start_time=''10:30'' where id=''CCT-X2''||BOOKING.TIME_CONFLICT',
    '11 改期到空檔：X2 11:00→12:00||update bookings set start_time=''12:00'' where id=''CCT-X2''||ok',
    '12 時長拉長撞到：X3 09:00 改 90 分||update bookings set duration=90 where id=''CCT-X3''||BOOKING.TIME_CONFLICT',
    '13 dbPut 的 upsert 改期撞課（BEFORE INSERT 用既有那列比對）||insert into bookings(id,coach_id,category,date,start_time,duration,venue_unit) values(''CCT-X2'',''T_CA'',''私人教練'',date ''2027-03-15'',''14:30'',60,''multi_2'') on conflict(id) do update set start_time=excluded.start_time||BOOKING.TIME_CONFLICT',
    '14 只改備註不檢查||update bookings set note=''memo'' where id=''CCT-A1''||ok',
    '15 未到課照樣占：A1 標未到課||update bookings set status=''no_show'' where id=''CCT-A1''||ok',
    '16 A1 未到課後，CA 10:00 訓練架 3 仍擋下||insert into bookings(id,coach_id,category,date,start_time,duration,venue_unit) values(''CCT-X7'',''T_CA'',''私人教練'',date ''2027-03-15'',''10:00'',60,''multi_3'')||BOOKING.TIME_CONFLICT',
    '17 未到課旗標也照樣占（no_show=true）||update bookings set status=''booked'', no_show=true where id=''CCT-A1''||ok',
    '18 旗標未到課後 CA 10:00 仍擋下||insert into bookings(id,coach_id,category,date,start_time,duration,venue_unit) values(''CCT-X7'',''T_CA'',''私人教練'',date ''2027-03-15'',''10:00'',60,''multi_3'')||BOOKING.TIME_CONFLICT',
    '19 取消才釋出：A1 取消||update bookings set status=''cancelled'', no_show=false where id=''CCT-A1''||ok',
    '20 A1 取消後 CA 10:00 可排||insert into bookings(id,coach_id,category,date,start_time,duration,venue_unit) values(''CCT-X8'',''T_CA'',''私人教練'',date ''2027-03-15'',''10:00'',60,''multi_3'')||ok',
    '21 恢復預約：A1 取消→恢復，10:00 已被 X8 占走 → 擋下||update bookings set status=''booked'' where id=''CCT-A1''||BOOKING.TIME_CONFLICT',
    '22 沒有教練的課不檢查（自主訓練 10:00 跑步機）||insert into bookings(id,coach_id,category,date,start_time,duration,venue_unit) values(''CCT-X9'',null,''自主訓練'',date ''2027-03-15'',''10:00'',60,''treadmill_1'')||ok',
    '23 團課換主責：G1 14:00 CC→CA（CA 14:00 有 A2，沒代課）擋下||update bookings set coach_id=''T_CA'' where id=''CCT-G1''||BOOKING.TIME_CONFLICT',
    '24 團課換主責：G2 15:00 主責 CC 代課 CB → 主責改 CA、代課照舊（實際教練仍是 CB）可換||update bookings set coach_id=''T_CA'' where id=''CCT-G2''||ok',
    '25 團課換主責：G3 17:00 主責 CC 代課 CA → 主責改 CA、清掉重複代課（實際教練仍是 CA）可換||update bookings set coach_id=''T_CA'', substitute_coach_id=null where id=''CCT-G3''||ok',
    '26 團課換主責：G4 16:00 CC→CB（CB 有空）可換||update bookings set coach_id=''T_CB'' where id=''CCT-G4''||ok',
    '27 已撞的舊資料：只簽到照常||update bookings set status=''checked_in'' where id=''CCT-L2''||ok',
    '28 已撞的舊資料：改到另一個撞課時段擋下||update bookings set start_time=''14:00'' where id=''CCT-L2''||BOOKING.TIME_CONFLICT',
    '29 已撞的舊資料：改到空檔可存||update bookings set start_time=''19:00'' where id=''CCT-L2''||ok'
  ]) loop
    if split_part(v,'||',1) like '23%' then
      -- 團課資料（團課教室只有一間，錯開時段）
      insert into bookings(id,coach_id,substitute_coach_id,category,date,start_time,duration,venue_unit) values
       ('CCT-G1',cc,null,'小班肌力',d,'14:00',60,'group_1'),
       ('CCT-G2',cc,cb,'小班肌力',d,'15:00',60,'group_1'),
       ('CCT-G3',cc,ca,'小班肌力',d,'17:00',60,'group_1'),
       ('CCT-G4',cc,null,'小班肌力',d,'16:00',60,'group_1');
    end if;
    if split_part(v,'||',1) like '27%' then
      -- 模擬已經撞在一起的舊資料（觸發器上線前就存在）：暫時用 replica 模式寫進去，跳過觸發器
      set local session_replication_role = replica;
      insert into bookings(id,coach_id,category,date,start_time,duration,venue_unit) values
       ('CCT-L1',cd,'私人教練',d,'18:00',60,'multi_1'),('CCT-L2',cd,'私人教練',d,'18:30',60,'multi_2'),
       ('CCT-L3',cd,'私人教練',d,'14:00',60,'multi_3');
      set local session_replication_role = origin;
    end if;
    n := n+1;
    declare res text := pg_temp.t(replace(replace(replace(replace(split_part(v,'||',2),'T_CA',ca),'T_CB',cb),'T_CC',cc),'T_CD',cd), split_part(v,'||',3));
    begin
      if res<>'PASS' then f := f+1; end if;
      r := r || chr(10) || res || '  ' || split_part(v,'||',1);
    end;
  end loop;
  raise exception 'RESULT % / % passed (rolled back, nothing kept)%', n-f, n, r;
end
$do$;
