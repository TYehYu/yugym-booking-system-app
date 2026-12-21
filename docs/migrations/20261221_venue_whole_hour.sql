-- 場地要整段空著才能排（2026-12-21，PR #7）—— 正式庫用。**還沒套用**：等 Dot 複驗、魚太太決定後才執行。
-- 魚太太：「預約場地都是60分鐘 沒有只使用30分鐘的情況 不能中途換場地」「不論1V1還是1V2 一堂課都是用一個場地」
--         「新增、改期、拖曳與換場地與會員自助預約，都要在伺服器儲存當下重新確認整段有空，並保存實際台號或場地」
--
-- 兩件事：
-- ① 觸發器 trg_bookings_venue_whole_hour：任何寫入 bookings 的路徑（前端 dbPut、會員 RPC、櫃檯 RPC、拖曳、換場地）
--    只要這一筆沒取消、沒標未到課，而且是新增、或日期／時間／時長／台號有改，就在儲存當下確認：
--      ・一定要有有效的實際台號（場地存在、號碼在 1～容量之間，例如 multi_2）——空的丟 VENUE.UNIT_REQUIRED，
--        只寫場地類型（multi）或亂寫的丟 VENUE.UNIT_INVALID。（2026-12-21 第三輪，魚太太：不能只存「一般區」或場地類型）
--      ・同一天同一個台號，整段時間沒有別的有效預約。撞到丟 VENUE.UNIT_BUSY:<台號>。
--      ・第四輪（Dot 複驗 aa29f4b）：台號先用 fn_venue_unit_norm 整理成統一寫法再存、再比對（'Multi_2'、' multi_2 '、
--        'multi 2'、'multi_02' 都是 multi_2），舊資料寫法不一致也當成同一台。只整理寫法，不補號。
--        正式庫 12/21 查過：有號碼的全是 multi_1～3、treadmill_1～2、group_1 這種寫法；另有 30 筆只寫場地類型
--        （multi 15、treadmill 13、group 2，都是 2026-07-28～10-13 的過去日期），不知道是哪一台，不擋任何一台、也不改。
--    任何一項不過就整筆不寫（RPC 裡連扣堂一起回滾）。從取消／未到課恢復而且有台號的，也再確認一次有沒有撞。
--    ・先拿「這一天」的交易鎖（pg_advisory_xact_lock），兩邊同時搶最後一台時排隊，後到的看得到先到的那筆 → 只有一筆成功。
--    ・沒改到時間或台號的寫入（簽到、備註、扣堂綁票）不檢查 —— 已經撞號的舊資料（例如 12/24 那組）不會因此簽不到。
--    ・dbPut 是 upsert：BEFORE INSERT 時若同 id 已存在，用既有那一列比對有沒有改到時間或台號。
--    ・舊資料沒有台號：只要不動時段或場地（改備註、簽到）就照常，不補號，畫面顯示「場地未記錄」；
--      一旦要改期／換場地，就得在那一次存進有效台號。
--    ・未到課（no_show 狀態或旗標）釋出場地，與前端 venueLoadAt 2026-08-24 的規則一致；取消的不算。
-- ② fn_create_booking 多一個參數 p_venue_unit：櫃檯一般教練課走這支 RPC 時，
--    原本只寫「一般區」（space_id=general），前端算好的台號整個遺失；現在同一筆 insert 就寫入台號，
--    撞到時①會讓整支 RPC 回 ok:false（含扣堂一起回滾）。
--    因為多了參數，要先 drop 舊的 12 參數版本再建（同名兩個版本並存，PostgREST 會分不出要叫哪一支）。
--    冪等比對**不**放台號：同一次操作重送時前端會因為第一筆已經占了那一台而算出別台，放進比對會誤判成衝突。
--
-- 套用順序（第三輪起）：**SQL 和 PR #7 的前端要一起上，建議閉館（21:00）後。**
--   ・只套 SQL、前端還是舊的：舊前端櫃檯新增不送台號 → 被①擋下（VENUE.UNIT_REQUIRED），櫃檯會新增不了教練課。
--   ・只發前端、SQL 還沒套：新前端多送 p_venue_unit，正式庫只有 12 參數的 fn_create_booking → 櫃檯新增會失敗。
--   做法：閉館後先套這支 SQL，接著合併 PR #7，等 GitHub Pages 更新好（通常一兩分鐘）再開放使用；出問題就跑退回檔。
-- 退回：20261221_venue_whole_hour_rollback.sql。

begin;

-- 第四輪（Dot 複驗 aa29f4b）：台號統一寫法。同一台不管寫成 'Multi_2'、' multi_2 '、'multi 2'、'multi-2'、'multi2'、'multi_02'、全形數字，
-- 都當成 'multi_2'。只整理寫法，不猜號碼：只寫場地類型的舊資料（'multi'）照原樣，仍然沒有號碼。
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

-- ② fn_create_booking 加 p_venue_unit
drop function if exists public.fn_create_booking(text,text,text,text,date,text,integer,text,text,text,text,text);
drop function if exists hr08_priv.fn_create_booking(text,text,text,text,date,text,integer,text,text,text,text,text);

create function hr08_priv.fn_create_booking(p_member_id text, p_coach_id text, p_category text, p_benefit_type text, p_date date, p_start_time text, p_duration integer DEFAULT 60, p_space_id text DEFAULT 'general'::text, p_resource_id text DEFAULT 'general_area'::text, p_note text DEFAULT NULL::text, p_ticket_id text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text, p_venue_unit text DEFAULT NULL::text)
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
$function$;
revoke all on function hr08_priv.fn_create_booking(text,text,text,text,date,text,integer,text,text,text,text,text,text) from public, anon, authenticated;

create function public.fn_create_booking(p_member_id text, p_coach_id text, p_category text, p_benefit_type text, p_date date, p_start_time text, p_duration integer DEFAULT 60, p_space_id text DEFAULT 'general'::text, p_resource_id text DEFAULT 'general_area'::text, p_note text DEFAULT NULL::text, p_ticket_id text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text, p_venue_unit text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
begin
  perform hr08.work_gate();
  return hr08_priv.fn_create_booking(p_member_id, p_coach_id, p_category, p_benefit_type, p_date, p_start_time, p_duration, p_space_id, p_resource_id, p_note, p_ticket_id, p_idempotency_key, p_venue_unit);
end $function$;
revoke all on function public.fn_create_booking(text,text,text,text,date,text,integer,text,text,text,text,text,text) from public, anon;
grant execute on function public.fn_create_booking(text,text,text,text,date,text,integer,text,text,text,text,text,text) to authenticated, service_role;

commit;
