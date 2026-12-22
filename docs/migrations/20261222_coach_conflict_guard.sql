-- 教練同時段只能一堂：資料庫儲存當下把關（2026-12-22，團課換教練／共用防衝堂，候選）—— 正式庫用。
-- **還沒套用**：等 Dot 複驗、PR #7 完成後再評估切換，由魚太太決定。
-- 魚太太：「場地有空不代表教練有空，兩種規則必須同時成立」「同一個教練也不會在同時段上到兩組客人」
--         「未到課仍占用原時段，堂數與鐘點費照現行規則。只有取消才依既有規則釋出」
--         「主責與代課必須分開判斷」
--
-- 為什麼要這一道：
--   原本只有櫃檯走 fn_create_booking 建立有票的單人課時，space_check 會在伺服器查教練衝堂。
--   團課／體驗建立、改期、拖曳、代課、換主責、團課換主責都是前端 dbPut／PATCH，只靠畫面上的快取判斷 ——
--   兩台裝置同時排同一位教練時兩邊都會過；團課換主責更是完全沒查。
--
-- 規則（與前端 coachSlotClash 同口徑）：
--   ・看「實際授課教練」＝ coalesce(代課, 主責)。有代課的那堂，主責那時段不算被占；代課那時段算。
--   ・同一天、時間重疊才算撞；前一堂結束＝下一堂開始不算（相鄰可排）。跟場地無關：不同場地、一般課對團課都算。
--   ・取消的不占；**未到課（no_show 狀態或旗標）照樣占**；同行第 2 台（sibling_of）沒有教練、不算；
--     已過期的待簽約卡位（沒票、沒合約、有會員、日期在今天以前）不占 —— 同前端 bkHoldExpired。
--   ・只在「這一筆的實際授課教練、日期、時間、時長有變」或「新增」或「從取消恢復」時檢查。
--     改備註、簽到、名單、綁票、標未到課都不檢查 —— 已經撞在一起的舊資料照常簽到、照常改備註。
--     換主責但代課沒變（實際上課的仍是代課）→ 實際授課教練沒變，不檢查。
--     取消代課 → 實際授課教練變回主責，要檢查主責那時段。
--   ・撞到丟 BOOKING.TIME_CONFLICT（前端 rpcBookingErrMsg／dbFriendlyError 都認得），整筆不寫；
--     在 fn_create_booking 裡連扣堂一起回滾（那支的 exception 區塊）。
--   ・先拿「這一天」的交易鎖，鍵與 PR #7 的 trg_bookings_venue_whole_hour 相同（'venue-unit-day:'||date），
--     場地與教練兩道檢查在同一天排同一個隊，兩台裝置同時排同一位教練時後到的看得到先到的那筆 → 只有一筆成功。
--     PR #7 還沒上也能單獨運作（鎖鍵只是一個字串）。
--   ・不改 space_check（它不把未到課算占用，比這道寬；這道是後面那一層，最後以這道為準）。
--   ・不碰票券、鐘點費算法、場地、簽到、權限：只讀 bookings，只在撞到時拒絕寫入。
--
-- 套用順序：這支跟前端可以分開上（舊前端只是看不懂錯誤碼，資料不會寫錯）；建議閉館（21:00）後、PR #7 之後。
--   上之前先用只讀查一次「今天以後已經撞在一起的教練課」有幾筆（下面最後一段），讓櫃檯知道哪幾堂之後改時間會被擋。
-- 退回：20261222_coach_conflict_guard_rollback.sql。

begin;

create or replace function public.fn_bookings_coach_conflict()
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
$fn$;
revoke all on function public.fn_bookings_coach_conflict() from public, anon, authenticated;

drop trigger if exists trg_bookings_coach_conflict on public.bookings;
create trigger trg_bookings_coach_conflict
  before insert or update on public.bookings
  for each row execute function public.fn_bookings_coach_conflict();

commit;

-- ── 套用前只讀查一次（不在交易裡，可單獨執行）：今天以後已經撞在一起的教練課 ──
-- select a.date, a.start_time, a.id a_id, b.id b_id, coalesce(a.substitute_coach_id,a.coach_id) coach
--   from bookings a join bookings b
--     on a.date=b.date and a.id<b.id
--    and coalesce(nullif(a.substitute_coach_id,''),a.coach_id)=coalesce(nullif(b.substitute_coach_id,''),b.coach_id)
--    and a.status::text<>'cancelled' and b.status::text<>'cancelled' and a.sibling_of is null and b.sibling_of is null
--    and (split_part(a.start_time,':',1)::int*60+split_part(a.start_time,':',2)::int)
--        < (split_part(b.start_time,':',1)::int*60+split_part(b.start_time,':',2)::int)+coalesce(b.duration,60)
--    and (split_part(b.start_time,':',1)::int*60+split_part(b.start_time,':',2)::int)
--        < (split_part(a.start_time,':',1)::int*60+split_part(a.start_time,':',2)::int)+coalesce(a.duration,60)
--  where a.date >= (now() at time zone 'Asia/Taipei')::date
--  order by 1,2;
