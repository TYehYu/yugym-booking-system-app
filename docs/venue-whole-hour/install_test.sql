-- 只給測試庫（yugym-sprint3-test）：裝上 trg_bookings_venue_whole_hour，並讓測試庫自己的 fn_create_booking 多收 p_venue_unit。
-- 測試庫的 fn_create_booking 內容跟正式庫不同（沒有 hr08_priv 那一層），所以這裡用「讀出現有定義 → 只加台號」的方式改，
-- 原本的定義存進 _vwh_backup，restore_test.sql 照原樣放回。正式庫用 docs/migrations/20261221_venue_whole_hour.sql。
do $t$
declare d text; nd text;
begin
  if (select md5(system_identifier::text) from pg_control_system())<>'dd3f15b319b142c234259b5746560bc2' then raise exception 'TEST_ONLY'; end if;
  create table if not exists public._vwh_backup(k text primary key, def text, saved_at timestamptz default now());
  revoke all on public._vwh_backup from anon, authenticated;
  d := pg_get_functiondef('public.fn_create_booking(text,text,text,text,date,text,integer,text,text,text,text,text)'::regprocedure);
  insert into public._vwh_backup(k,def) values('fn_create_booking',d) on conflict (k) do nothing;
  nd := replace(d, 'p_idempotency_key text DEFAULT NULL::text)', 'p_idempotency_key text DEFAULT NULL::text, p_venue_unit text DEFAULT NULL::text)');
  nd := replace(nd, 'idempotency_key, created_at, requested_ticket_id)', 'idempotency_key, created_at, requested_ticket_id, venue_unit)');
  nd := replace(nd, 'p_idempotency_key, now(), p_ticket_id);', 'p_idempotency_key, now(), p_ticket_id, nullif(btrim(p_venue_unit),''''));');
  if nd = d or position('venue_unit)' in nd)=0 or position('nullif(btrim(p_venue_unit)' in nd)=0 then raise exception 'PATCH_FAILED'; end if;
  drop function public.fn_create_booking(text,text,text,text,date,text,integer,text,text,text,text,text);
  execute nd;
  grant execute on function public.fn_create_booking(text,text,text,text,date,text,integer,text,text,text,text,text,text) to anon, authenticated, service_role;
  -- 觸發器：與正式庫 migration 同一份
  execute $x$create or replace function public.fn_bookings_venue_whole_hour()
returns trigger
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $fn$
declare
  v_old  public.bookings%rowtype;
  v_ns   int;
  v_ne   int;
  v_hit  text;
begin
  if new.venue_unit is null or new.status::text = 'cancelled' or coalesce(new.no_show,false) then
    return new;
  end if;
  if tg_op = 'UPDATE' then
    v_old := old;
  else
    select * into v_old from public.bookings where id = new.id;
  end if;
  if v_old.id is not null
     and v_old.date is not distinct from new.date
     and v_old.start_time is not distinct from new.start_time
     and coalesce(v_old.duration,60) = coalesce(new.duration,60)
     and v_old.venue_unit is not distinct from new.venue_unit
     and v_old.status::text <> 'cancelled'
     and not coalesce(v_old.no_show,false) then
    return new;   -- 沒改到時間或台號
  end if;

  perform pg_advisory_xact_lock(hashtextextended('venue-unit-day:'||new.date::text, 0));

  v_ns := split_part(new.start_time,':',1)::int*60 + split_part(new.start_time,':',2)::int;
  v_ne := v_ns + coalesce(new.duration,60);
  select b.id into v_hit
    from public.bookings b
   where b.date = new.date
     and b.venue_unit = new.venue_unit
     and b.id <> new.id
     and b.status::text <> 'cancelled'
     and not coalesce(b.no_show,false)
     and (split_part(b.start_time,':',1)::int*60 + split_part(b.start_time,':',2)::int) < v_ne
     and (split_part(b.start_time,':',1)::int*60 + split_part(b.start_time,':',2)::int) + coalesce(b.duration,60) > v_ns
   limit 1;
  if v_hit is not null then
    raise exception 'VENUE.UNIT_BUSY:%', new.venue_unit using errcode = 'P0001';
  end if;
  return new;
end
$fn$$x$;
  execute 'revoke all on function public.fn_bookings_venue_whole_hour() from public, anon, authenticated';
  execute 'drop trigger if exists trg_bookings_venue_whole_hour on public.bookings';
  execute 'create trigger trg_bookings_venue_whole_hour before insert or update on public.bookings for each row execute function public.fn_bookings_venue_whole_hour()';
end $t$;
