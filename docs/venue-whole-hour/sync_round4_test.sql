-- 只給測試庫（yugym-sprint3-test）：PR #7 第四輪。裝上台號統一寫法的函式 fn_venue_unit_norm，觸發器換成第四輪版本
-- （內容直接取自 docs/migrations/20261221_venue_whole_hour.sql）。restore_test.sql 會一併拿掉。
do $g$ begin
  if (select md5(system_identifier::text) from pg_control_system())<>'dd3f15b319b142c234259b5746560bc2' then raise exception 'TEST_ONLY'; end if;
end $g$;
create or replace function public.fn_venue_unit_norm(p text)
returns text
language sql
immutable
parallel safe
set search_path to 'pg_catalog'
as $n$
  select case
    when p is null or regexp_replace(p, '\s', '', 'g') = '' then null
    else regexp_replace(
           regexp_replace(
             translate(lower(regexp_replace(p, '^\s+|\s+$', '', 'g')), '０１２３４５６７８９＿－', '0123456789_-'),
             '[\s_-]+', '_', 'g'),
           '^([a-z]+)_?0*([0-9]+)$', '\1_\2')
  end
$n$;

create or replace function public.fn_bookings_venue_whole_hour()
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
  -- 第四輪：先把這一筆的台號整理成統一寫法再存（只整理寫法，不補號）
  if new.venue_unit is not null then
    new.venue_unit := public.fn_venue_unit_norm(new.venue_unit);
  end if;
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
          or public.fn_venue_unit_norm(v_old.venue_unit) is distinct from new.venue_unit;   -- 只是寫法不同不算換場地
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
     and public.fn_venue_unit_norm(b.venue_unit) = new.venue_unit   -- 第四輪：舊資料寫法不一致也當成同一台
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
$fn$;
revoke all on function public.fn_bookings_venue_whole_hour() from public, anon, authenticated;
revoke all on function public.fn_venue_unit_norm(text) from public, anon;
grant execute on function public.fn_venue_unit_norm(text) to authenticated, service_role;

drop trigger if exists trg_bookings_venue_whole_hour on public.bookings;
create trigger trg_bookings_venue_whole_hour
  before insert or update on public.bookings
  for each row execute function public.fn_bookings_venue_whole_hour();
