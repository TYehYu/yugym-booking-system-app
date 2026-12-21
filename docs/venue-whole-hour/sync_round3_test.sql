-- 只給測試庫（yugym-sprint3-test）：PR #7 第三輪。
-- ① 把測試庫的會員新增（fn_member_self_book）、會員換場地（fn_member_self_venue）、櫃檯新增（fn_create_booking）
--    換成**正式庫現在的內容**（正式庫在 hr08_priv 那一層，這裡放在 public），讓測試走的是正式的寫入流程；
--    會員改期（fn_member_self_reschedule）測試庫跟正式庫本來就一樣，不動。
--    fn_create_booking 是正式庫內容＋p_venue_unit（＝ docs/migrations/20261221_venue_whole_hour.sql 那份）。
-- ② 觸發器換成第三輪版本（空台號、只寫場地類型都擋）。
-- 測試庫原本的定義存在 public._vwh_backup，restore_test.sql 放回。
do $t$
declare d text;
begin
  if (select md5(system_identifier::text) from pg_control_system())<>'dd3f15b319b142c234259b5746560bc2' then raise exception 'TEST_ONLY'; end if;
  create table if not exists public._vwh_backup(k text primary key, def text, saved_at timestamptz default now());
  revoke all on public._vwh_backup from anon, authenticated;
  insert into public._vwh_backup(k,def) values
    ('fn_member_self_book', pg_get_functiondef('public.fn_member_self_book(date,text,text,text,text,integer)'::regprocedure)),
    ('fn_member_self_venue', pg_get_functiondef('public.fn_member_self_venue(text,text,integer)'::regprocedure))
  on conflict (k) do nothing;
  execute $s1$CREATE OR REPLACE FUNCTION public.fn_member_self_book(p_date date, p_start_time text, p_ticket_id text, p_venue_unit text DEFAULT NULL::text, p_family_user text DEFAULT NULL::text, p_units integer DEFAULT 1)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_mid text := current_member_id();
        v_tk member_tickets%rowtype;
        v_tt ticket_types%rowtype;
        v_bid text := gen_short_id('BK-');
        v_ns int; v_dow int; v_bh int[];
        v_cap int; v_made int := 1; v_i int; v_unit text;
begin
  if v_mid is null then return jsonb_build_object('ok',false,'error_code','AUTH.FORBIDDEN'); end if;
  if p_date < (now() at time zone 'Asia/Taipei')::date then return jsonb_build_object('ok',false,'error_code','BOOKING.PAST_DATE'); end if;
  select * into v_tk from member_tickets where id=p_ticket_id for update;
  if not found or v_tk.member_id <> v_mid then return jsonb_build_object('ok',false,'error_code','AUTH.FORBIDDEN'); end if;
  if v_tk.status is distinct from 'usable' or coalesce(v_tk.sessions_remaining,0) < 1
     or (v_tk.expire_date is not null and v_tk.expire_date < p_date) then
    return jsonb_build_object('ok',false,'error_code','POINT.EMPTY');
  end if;
  select * into v_tt from ticket_types where id=v_tk.ticket_type_id;
  if not found or v_tt.category::text <> '自主訓練' then return jsonb_build_object('ok',false,'error_code','TICKET.WRONG_TYPE'); end if;
  v_ns := split_part(p_start_time,':',1)::int*60 + split_part(p_start_time,':',2)::int;

  v_bh := fn_biz_hours(p_date);
  if v_ns < v_bh[1] or v_ns + 60 > v_bh[2] then
    return jsonb_build_object('ok',false,'error_code','BOOKING.CLOSED_HOURS');
  end if;

  if coalesce(v_tt.time_restricted,false) then
    v_dow := extract(dow from p_date)::int;
    if v_dow in (0,6) or v_ns + 60 > 1080 then return jsonb_build_object('ok',false,'error_code','TICKET.TIME_RESTRICTED'); end if;
  end if;

  -- 同時段重複：只擋「非自主訓練」的重疊；指定家庭使用人時放行（2026-08-03）——
  -- 防呆防的是同一個人分身，具名使用人＝不是本人在用這個時段。
  if nullif(trim(coalesce(p_family_user,'')),'') is null
     and exists (select 1 from bookings b where b.member_id=v_mid and b.date=p_date and b.status<>'cancelled'
      and b.category::text <> '自主訓練'
      and (split_part(b.start_time,':',1)::int*60+split_part(b.start_time,':',2)::int) < v_ns+60
      and (split_part(b.start_time,':',1)::int*60+split_part(b.start_time,':',2)::int)+coalesce(b.duration,60) > v_ns) then
    return jsonb_build_object('ok',false,'error_code','BOOKING.DUP');
  end if;

  if p_venue_unit is not null and exists (select 1 from bookings b where b.date=p_date and b.status<>'cancelled' and b.venue_unit=p_venue_unit
      and (split_part(b.start_time,':',1)::int*60+split_part(b.start_time,':',2)::int) < v_ns+60
      and (split_part(b.start_time,':',1)::int*60+split_part(b.start_time,':',2)::int)+coalesce(b.duration,60) > v_ns) then
    return jsonb_build_object('ok',false,'error_code','BOOKING.RESOURCE_BUSY');
  end if;

  insert into bookings (id,member_id,coach_id,ticket_id,ticket_type_id,category,date,start_time,duration,status,recurring,venue_unit,trial_name,created_by,created_at)
  values (v_bid,v_mid,null,v_tk.id,v_tk.ticket_type_id,'自主訓練'::ticket_category,p_date,p_start_time,60,'booked',false,p_venue_unit,
          nullif(trim(coalesce(p_family_user,'')),''),v_mid,now());
  update member_tickets set sessions_remaining=sessions_remaining-1 where id=v_tk.id;
  insert into ticket_logs (id,ticket_id,action,delta,booking_id,operator,note)
  values (gen_short_id('LG-'),v_tk.id,'deduct',-1,v_bid,v_mid,'會員自行預約扣點'||case when nullif(trim(coalesce(p_family_user,'')),'') is not null then '（使用人：'||trim(p_family_user)||'）' else '' end);

  /* 跑步機第 2 台起：同行使用、不另外扣點。台數不信任前端，這裡自己找還空著的。 */
  if coalesce(p_units,1) > 1 and split_part(coalesce(p_venue_unit,''),'_',1) = 'treadmill' then
    select coalesce(capacity,2) into v_cap from venues where id='treadmill';
    v_cap := coalesce(v_cap,2);
    for v_i in 1..v_cap loop
      exit when v_made >= p_units;
      v_unit := 'treadmill_'||v_i;
      if v_unit = p_venue_unit then continue; end if;
      if exists (select 1 from bookings b where b.date=p_date and b.status<>'cancelled' and b.venue_unit=v_unit
          and (split_part(b.start_time,':',1)::int*60+split_part(b.start_time,':',2)::int) < v_ns+60
          and (split_part(b.start_time,':',1)::int*60+split_part(b.start_time,':',2)::int)+coalesce(b.duration,60) > v_ns) then
        continue;
      end if;
      insert into bookings (id,member_id,coach_id,ticket_id,ticket_type_id,category,date,start_time,duration,status,recurring,venue_unit,sibling_of,trial_name,created_by,created_at,note)
      values (gen_short_id('BK-'),v_mid,null,null,v_tk.ticket_type_id,'自主訓練'::ticket_category,p_date,p_start_time,60,'booked',false,v_unit,v_bid,
              nullif(trim(coalesce(p_family_user,'')),''),v_mid,now(),'同行使用（跑步機）・不另外扣點');
      v_made := v_made + 1;
    end loop;
  end if;

  perform desk_alert(v_mid,'self_book','　自行預約了自主訓練',
    to_char(p_date,'MM/DD')||' '||p_start_time||'　自主訓練'
    ||case when v_made>1 then '（跑步機 '||v_made||' 台）' else '' end
    ||case when nullif(trim(coalesce(p_family_user,'')),'') is not null then '（使用人：'||trim(p_family_user)||'）' else '' end);
  return jsonb_build_object('ok',true,'booking_id',v_bid,'remaining_after',v_tk.sessions_remaining-1,'units',v_made);
exception when others then return jsonb_build_object('ok',false,'error_code',SQLERRM);
end $function$
$s1$;
  execute $s2$CREATE OR REPLACE FUNCTION public.fn_member_self_venue(p_booking_id text, p_venue_unit text, p_units integer DEFAULT 1)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_mid text := current_member_id();
        b bookings%rowtype; v_ns int; v_ne int; v_cap int; v_made int := 1; v_i int; v_unit text; v_old text;
begin
  if v_mid is null then return jsonb_build_object('ok',false,'error_code','AUTH.FORBIDDEN'); end if;
  if nullif(trim(coalesce(p_venue_unit,'')),'') is null then return jsonb_build_object('ok',false,'error_code','VENUE.MISSING'); end if;
  select * into b from bookings where id=p_booking_id for update;
  if not found or b.member_id is distinct from v_mid then return jsonb_build_object('ok',false,'error_code','AUTH.FORBIDDEN'); end if;
  if b.sibling_of is not null then return jsonb_build_object('ok',false,'error_code','BOOKING.NOT_ROOT'); end if;
  if b.category::text <> '自主訓練' or b.status::text <> 'booked' then return jsonb_build_object('ok',false,'error_code','BOOKING.NOT_RESCHEDULABLE'); end if;
  if ((b.date || ' ' || b.start_time)::timestamp at time zone 'Asia/Taipei') <= now() then
    return jsonb_build_object('ok',false,'error_code','BOOKING.TOO_LATE');
  end if;
  v_ns := split_part(b.start_time,':',1)::int*60 + split_part(b.start_time,':',2)::int;
  v_ne := v_ns + coalesce(b.duration,60);
  v_old := coalesce(b.venue_unit,'');

  update bookings set status='cancelled' where sibling_of=b.id and status<>'cancelled';

  if exists (select 1 from bookings x where x.date=b.date and x.status<>'cancelled' and x.venue_unit=p_venue_unit and x.id<>b.id
      and (split_part(x.start_time,':',1)::int*60+split_part(x.start_time,':',2)::int) < v_ne
      and (split_part(x.start_time,':',1)::int*60+split_part(x.start_time,':',2)::int)+coalesce(x.duration,60) > v_ns) then
    raise exception 'BOOKING.RESOURCE_BUSY';
  end if;
  update bookings set venue_unit=p_venue_unit where id=b.id;

  if coalesce(p_units,1) > 1 and split_part(p_venue_unit,'_',1) = 'treadmill' then
    select coalesce(capacity,2) into v_cap from venues where id='treadmill';
    v_cap := coalesce(v_cap,2);
    for v_i in 1..v_cap loop
      exit when v_made >= p_units;
      v_unit := 'treadmill_'||v_i;
      if v_unit = p_venue_unit then continue; end if;
      if exists (select 1 from bookings x where x.date=b.date and x.status<>'cancelled' and x.venue_unit=v_unit
          and (split_part(x.start_time,':',1)::int*60+split_part(x.start_time,':',2)::int) < v_ne
          and (split_part(x.start_time,':',1)::int*60+split_part(x.start_time,':',2)::int)+coalesce(x.duration,60) > v_ns) then
        continue;
      end if;
      insert into bookings (id,member_id,coach_id,ticket_id,ticket_type_id,category,date,start_time,duration,status,recurring,venue_unit,sibling_of,trial_name,created_by,created_at,note)
      values (gen_short_id('BK-'),v_mid,null,null,b.ticket_type_id,'自主訓練'::ticket_category,b.date,b.start_time,coalesce(b.duration,60),'booked',false,v_unit,b.id,
              b.trial_name,v_mid,now(),'同行使用（跑步機）・不另外扣點');
      v_made := v_made + 1;
    end loop;
  end if;

  perform desk_alert(v_mid,'self_move','　自行改了自主訓練的場地',
    to_char(b.date,'MM/DD')||' '||b.start_time||'　'||coalesce(nullif(split_part(v_old,'_',1),''),'—')||' → '||split_part(p_venue_unit,'_',1)
    ||case when v_made>1 then '（跑步機 '||v_made||' 台）' else '' end);
  return jsonb_build_object('ok',true,'booking_id',b.id,'units',v_made);
exception when others then return jsonb_build_object('ok',false,'error_code',SQLERRM);
end $function$
$s2$;
  execute $s3$CREATE OR REPLACE FUNCTION public.fn_create_booking(p_member_id text, p_coach_id text, p_category text, p_benefit_type text, p_date date, p_start_time text, p_duration integer DEFAULT 60, p_space_id text DEFAULT 'general'::text, p_resource_id text DEFAULT 'general_area'::text, p_note text DEFAULT NULL::text, p_ticket_id text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text, p_venue_unit text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_booking text := gen_short_id('BK-');
  v_consume jsonb;
  v_qty int := 1;
  v_ref text;
  v_actor text;
  v_existing bookings%rowtype;
begin
  if not is_any_staff() then
    if current_member_id() is null or current_member_id() <> p_member_id then
      return jsonb_build_object('ok',false,'error_code','AUTH.FORBIDDEN');
    end if;
  end if;

  -- 操作者（2026-08-04）：員工記員工 id、會員記會員 id，事後才追得到是誰建的
  v_actor := coalesce(current_employee_id(), current_member_id());

  if p_idempotency_key is not null then
    if length(btrim(p_idempotency_key))=0 or length(p_idempotency_key)>200 then
      return jsonb_build_object('ok',false,'error_code','IDEMPOTENCY.BAD_KEY');
    end if;
    -- Serialise only the same operation, before checking its receipt or consuming tickets.
    perform pg_advisory_xact_lock(hashtextextended('booking-create:'||p_idempotency_key,0));
    select * into v_existing from bookings where idempotency_key=p_idempotency_key;
    if found then
      if jsonb_build_array(v_existing.member_id,v_existing.coach_id,v_existing.category::text,
           v_existing.benefit_type,v_existing.date,v_existing.start_time,v_existing.duration,
           v_existing.space_id,v_existing.resource_id,v_existing.note,v_existing.requested_ticket_id,v_existing.created_by)
         is distinct from jsonb_build_array(p_member_id,p_coach_id,p_category,p_benefit_type,
           p_date,p_start_time,p_duration,p_space_id,p_resource_id,p_note,p_ticket_id,v_actor) then
        return jsonb_build_object('ok',false,'error_code','IDEMPOTENCY.CONFLICT');
      end if;
      if v_existing.status::text='cancelled' then
        return jsonb_build_object('ok',false,'error_code','IDEMPOTENCY.CANCELLED');
      end if;
      return jsonb_build_object('ok',true,'booking_id',v_existing.id,'benefit_ref',v_existing.ticket_id,
        'already',true,'remaining_after',(select sessions_remaining from member_tickets where id=v_existing.ticket_id));
    end if;
  end if;

  perform space_check(p_space_id, p_resource_id, p_date, p_start_time, p_duration, p_coach_id, null);

  -- 2026-12-21：台號跟著同一筆 insert 寫入；整段有沒有空由 trg_bookings_venue_whole_hour 在這裡當下確認
  insert into bookings (id, member_id, coach_id, category, benefit_type, date, start_time, duration,
                        status, space_id, resource_id, reward_status, note, created_by, created_at, idempotency_key, requested_ticket_id, venue_unit)
  values (v_booking, p_member_id, p_coach_id, p_category::ticket_category, p_benefit_type, p_date,
          p_start_time, p_duration, 'booked', p_space_id, p_resource_id, 'pending', p_note, v_actor, now(), p_idempotency_key, p_ticket_id, nullif(btrim(p_venue_unit),''));

  if p_ticket_id is not null and p_benefit_type <> 'none' then
    v_consume := benefit_consume_ticket(p_ticket_id, p_member_id, v_qty, v_booking);
  else
    v_consume := benefit_consume(p_member_id, p_benefit_type, v_qty, v_booking);
  end if;

  v_ref := v_consume->>'benefit_ref';
  update bookings b set ticket_id = v_ref,
         ticket_type_id = (select mt.ticket_type_id from member_tickets mt where mt.id = v_ref)
   where b.id = v_booking;

  return jsonb_build_object('ok',true,'booking_id',v_booking,'benefit_ref',v_ref,
                            'remaining_after', v_consume->'remaining_after');
exception when others then
  return jsonb_build_object('ok',false,'error_code',sqlerrm);
end
$function$$s3$;
  execute $s4$create or replace function public.fn_bookings_venue_whole_hour()
returns trigger
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $fn$
declare
  v_old   public.bookings%rowtype;
  v_ns    int;
  v_ne    int;
  v_hit   text;
  v_vid   text;
  v_no    text;
  v_cap   int;
  v_moved boolean;
begin
  -- 取消、未到課（狀態或旗標）不占場地，不檢查
  if new.status::text in ('cancelled','no_show') or coalesce(new.no_show,false) then
    return new;
  end if;
  if tg_op = 'UPDATE' then
    v_old := old;
  else
    select * into v_old from public.bookings where id = new.id;   -- dbPut 是 upsert：同 id 已存在就當成修改
  end if;
  -- 這次有沒有動到時段或場地（新增一定算）
  v_moved := v_old.id is null
          or v_old.date is distinct from new.date
          or v_old.start_time is distinct from new.start_time
          or coalesce(v_old.duration,60) <> coalesce(new.duration,60)
          or v_old.venue_unit is distinct from new.venue_unit;
  if not v_moved then
    -- 沒動時段或場地（簽到、備註、綁票、名單）：照常。只有「從取消／未到課恢復」而且有台號時才要再確認
    if not (v_old.status::text in ('cancelled','no_show') or coalesce(v_old.no_show,false)) or new.venue_unit is null then
      return new;
    end if;
  end if;

  -- 2026-12-21 第三輪（魚太太）：要分配場地的課，新約／改期／拖曳／換場地都要存有效的實際台號，
  -- 不能是空的、不能只是場地類型（multi）或「一般區」。所有課別（教練課、體驗、自主訓練、團課、按摩、場租）都要場地。
  if v_moved then
    if nullif(btrim(coalesce(new.venue_unit,'')),'') is null then
      raise exception 'VENUE.UNIT_REQUIRED' using errcode = 'P0001';
    end if;
    v_vid := split_part(new.venue_unit,'_',1);
    v_no  := split_part(new.venue_unit,'_',2);
    select capacity into v_cap from public.venues where id = v_vid and coalesce(active,true);
    if v_cap is null or v_no !~ '^[0-9]+$' or v_no::int < 1 or v_no::int > v_cap
       or new.venue_unit <> v_vid||'_'||v_no then
      raise exception 'VENUE.UNIT_INVALID:%', new.venue_unit using errcode = 'P0001';
    end if;
  end if;

  perform pg_advisory_xact_lock(hashtextextended('venue-unit-day:'||new.date::text, 0));

  v_ns := split_part(new.start_time,':',1)::int*60 + split_part(new.start_time,':',2)::int;
  v_ne := v_ns + coalesce(new.duration,60);
  select b.id into v_hit
    from public.bookings b
   where b.date = new.date
     and b.venue_unit = new.venue_unit
     and b.id <> new.id
     and b.status::text not in ('cancelled','no_show')
     and not coalesce(b.no_show,false)
     and (split_part(b.start_time,':',1)::int*60 + split_part(b.start_time,':',2)::int) < v_ne
     and (split_part(b.start_time,':',1)::int*60 + split_part(b.start_time,':',2)::int) + coalesce(b.duration,60) > v_ns
   limit 1;
  if v_hit is not null then
    raise exception 'VENUE.UNIT_BUSY:%', new.venue_unit using errcode = 'P0001';
  end if;
  return new;
end
$fn$$s4$;
  execute 'revoke all on function public.fn_bookings_venue_whole_hour() from public, anon, authenticated';
  execute 'drop trigger if exists trg_bookings_venue_whole_hour on public.bookings';
  execute 'create trigger trg_bookings_venue_whole_hour before insert or update on public.bookings for each row execute function public.fn_bookings_venue_whole_hour()';
end $t$;
