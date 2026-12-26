-- ═══════════════════════════════════════════════════════════════════════════
-- 特休確認單的 LINE 通知：發送紀錄表＋四支函式
-- 狀態：候選，尚未在正式庫或測試庫執行。套用要業主本人同意。
-- 不改任何既有資料表、資料、函式或觸發器，只新增；退回用同資料夾的 rollback.sql。
--
-- 誰做什麼
--   老闆的瀏覽器 → Edge Function line-leave-choice-notify（帶老闆自己的登入）
--     ① fn_leave_choice_line_claim   用老闆的身分呼叫：驗身分、期限、狀態，搶下「這次發送」
--     ② fn_leave_choice_line_payload 只有 service_role：拿收件的 LINE 與文字
--     ③ 打 LINE（X-Line-Retry-Key＝這一筆的 id，同一筆重送 LINE 不會收兩次）
--     ④ fn_leave_choice_line_finish  只有 service_role：記結果
--   管理員畫面用 fn_leave_choice_line_status 讀狀態。
--   LINE 使用者代碼從頭到尾不會回到瀏覽器。
-- ═══════════════════════════════════════════════════════════════════════════
begin;

do $g$
begin
  if to_regclass('public.leave_choice_cases') is null
     or to_regprocedure('public.fn_leave_choice_is_owner()') is null
     or to_regprocedure('public.fn_leave_lock_actors(text)') is null
     or to_regprocedure('public.fn_leave_assert_admin()') is null
     or to_regprocedure('hr08.work_gate()') is null then
    raise exception 'RELEASE 中止：缺少特休確認單的既有物件';
  end if;
  if to_regclass('public.leave_choice_line_sends') is not null
     or exists(select 1 from pg_proc where pronamespace='public'::regnamespace and proname like 'fn\_leave\_choice\_line\_%') then
    raise exception 'RELEASE 中止：同名物件已存在（不覆蓋）';
  end if;
end $g$;

-- ── 發送紀錄 ────────────────────────────────────────────────────────────────
-- status：sending 發送中／sent LINE 已收下／failed LINE 明確拒收／unknown 連線中斷、結果不明
-- recipient_fp 只存指紋，用來確認重送時收件人沒換；不另存一份 LINE 使用者代碼。
create table public.leave_choice_line_sends (
  id            uuid primary key default gen_random_uuid(),
  case_id       text not null references public.leave_choice_cases(id),
  case_revision integer not null check (case_revision >= 0),
  send_day      date not null,
  status        text not null check (status in ('sending','sent','failed','unknown')),
  message       text not null,
  recipient_fp  text not null,
  requested_by  text not null references public.employees(id) on update restrict on delete restrict,
  attempts      integer not null default 1 check (attempts >= 1),
  http_status   integer,
  created_at    timestamptz not null default clock_timestamp(),
  claimed_at    timestamptz not null default clock_timestamp(),
  finished_at   timestamptz
);
-- 防重複的最後一道：同一張單、同一個版次、同一天，最多一筆不是失敗的
create unique index leave_choice_line_sends_once
  on public.leave_choice_line_sends (case_id, case_revision, send_day) where status <> 'failed';
create index leave_choice_line_sends_case on public.leave_choice_line_sends (case_id, created_at desc);

alter table public.leave_choice_line_sends enable row level security;
-- 刻意不建 policy、不給 authenticated：這張表只能經過下面的函式（同其他 leave_choice_* 表）
revoke all on public.leave_choice_line_sends from public, anon, authenticated, service_role;
grant select on public.leave_choice_line_sends to service_role;

-- ── 文字：只有這一個出處，預覽和實際發送都用它。不寫時數、金額、退回原因 ──────
create function public.fn_leave_choice_line_text(p_name text, p_year integer, p_status text)
returns text language sql stable set search_path to 'pg_catalog' as $f$
  select concat_ws(E'\n',
    '【有肌訓練 自動訊息】',
    '特休確認單',
    '',
    p_name || ' 您好，',
    case when p_status = 'returned' then '您上次送出的特休選擇已退回，' else '您的 ' || p_year || ' 年度特休確認單可以填寫了，' end,
    case when p_status = 'returned' then '請在 12/31 前登入系統重新選擇，退回原因登入後可以看到。' else '請在 12/31 前登入系統選擇。' end,
    '',
    '點這裡直接開啟（用自己的員工帳號登入）：',
    'https://tyehyu.github.io/yugym-booking-system-app/?go=leave-choice&openExternalBrowser=1#staff',
    '',
    '這是系統訊息，不需回覆。')
$f$;

-- ── ① 狀態（管理員追蹤清單旁邊那一行）──────────────────────────────────────
create function public.fn_leave_choice_line_status(p_year integer default null)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','public','pg_temp' as $f$
declare v_owner boolean; v_open boolean; v_rows jsonb; v_today date := public.fn_leave_today(); v_me text;
begin
  perform hr08.work_gate();
  v_me := public.fn_leave_assert_admin();
  if p_year is null then p_year := extract(year from v_today)::integer; end if;
  if p_year not between 2026 and 9998 then raise exception 'LEAVE.BAD_ARGS'; end if;
  v_owner := public.fn_leave_choice_is_owner();
  v_open := v_today >= make_date(p_year,12,1) and v_today < make_date(p_year+1,1,1);
  select coalesce(jsonb_agg(jsonb_build_object(
      'caseId', c.id, 'revision', c.revision,
      'block', case
        when c.status not in ('pending','returned') then 'done'
        when not v_open then 'closed'
        when public.fn_leave_emp_eligible(e.id)->>'state' is distinct from 'eligible' or e.status::text is distinct from 'active' then 'not_applicable'
        when e.id = v_me then 'self'
        when nullif(btrim(e.line_user_id),'') is null then 'not_bound'
        when e.line_notify is not true then 'notify_off'
        when l.status = 'sent' and l.send_day = v_today then 'sent_today'
        when l.status = 'sending' and l.claimed_at > clock_timestamp() - interval '90 seconds' then 'sending'
        else null end,
      'last', case when l.id is null then null else jsonb_build_object('status',
          case when l.status = 'sending' and l.claimed_at <= clock_timestamp() - interval '90 seconds' then 'unknown' else l.status end,
          'http', l.http_status, 'at', to_char(coalesce(l.finished_at,l.claimed_at) at time zone 'Asia/Taipei','MM/DD HH24:MI')) end,
      'preview', case when v_owner and c.status in ('pending','returned')
        then public.fn_leave_choice_line_text(coalesce(nullif(btrim(e.name_en),''),e.name), c.year, c.status) else null end
    ) order by c.id), '[]'::jsonb) into v_rows
  from public.leave_choice_cases c
  join public.employees e on e.id = c.emp_id
  left join lateral (select * from public.leave_choice_line_sends s
     where s.case_id = c.id and s.case_revision = c.revision order by s.created_at desc limit 1) l on true
  where c.year = p_year;
  return jsonb_build_object('isOwner', v_owner, 'year', p_year, 'items', v_rows);
end $f$;

-- ── ② 搶下這次發送（老闆本人的登入）────────────────────────────────────────
create function public.fn_leave_choice_line_claim(p_case text, p_revision integer)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','public','pg_temp' as $f$
declare c public.leave_choice_cases%rowtype; e public.employees%rowtype; s public.leave_choice_line_sends%rowtype;
  v_actor text; v_day date; v_fp text; v_id uuid;
begin
  perform hr08.work_gate();
  if p_case is null or length(p_case) not between 1 and 100 or p_revision is null then raise exception 'LEAVE.BAD_ARGS'; end if;
  select * into c from public.leave_choice_cases where id = p_case;
  if not found then
    -- 不是老闆的人也拿不到「有沒有這張單」的線索
    if not public.fn_leave_choice_is_owner() then raise exception 'LEAVE.FORBIDDEN'; end if;
    raise exception 'LEAVE.CASE_NOT_FOUND';
  end if;
  -- 鎖的順序同 fn_leave_choice_action：員工 → 核准人 → 單子
  perform public.fn_leave_lock_emp(c.emp_id);
  v_actor := public.fn_leave_lock_actors(c.emp_id);
  if v_actor = c.emp_id then raise exception 'LEAVE.SELF_APPROVAL'; end if;
  select * into c from public.leave_choice_cases where id = p_case for update;
  select * into e from public.employees where id = c.emp_id;
  v_day := (clock_timestamp() at time zone 'Asia/Taipei')::date;
  if v_day < make_date(c.year,12,1) or v_day >= make_date(c.year+1,1,1) then raise exception 'LEAVE.WINDOW_CLOSED'; end if;
  if c.revision is distinct from p_revision then raise exception 'LEAVE.STALE'; end if;
  if c.status not in ('pending','returned') then raise exception 'LEAVE.LINE_NOT_NEEDED'; end if;
  if e.status::text is distinct from 'active' or public.fn_leave_emp_eligible(e.id)->>'state' is distinct from 'eligible' then raise exception 'LEAVE.NOT_APPLICABLE'; end if;
  if nullif(btrim(e.line_user_id),'') is null then raise exception 'LEAVE.LINE_NOT_BOUND'; end if;
  if e.line_notify is not true then raise exception 'LEAVE.LINE_NOTIFY_OFF'; end if;
  v_fp := md5(e.line_user_id);

  if exists(select 1 from public.leave_choice_line_sends x where x.case_id=c.id and x.case_revision=c.revision and x.status='sent' and x.send_day=v_day) then
    raise exception 'LEAVE.LINE_ALREADY_SENT';
  end if;
  -- 上一次結果不明：23 小時內沿用同一筆（同一把 LINE 重送鑰匙，LINE 收過就不會再送第二則）
  select * into s from public.leave_choice_line_sends x
   where x.case_id=c.id and x.case_revision=c.revision and x.status in ('sending','unknown')
     and x.created_at > clock_timestamp() - interval '23 hours'
   order by x.created_at desc limit 1 for update;
  if found then
    if s.status='sending' and s.claimed_at > clock_timestamp() - interval '90 seconds' then raise exception 'LEAVE.LINE_IN_PROGRESS'; end if;
    if s.recipient_fp = v_fp then
      update public.leave_choice_line_sends set status='sending', send_day=v_day, claimed_at=clock_timestamp(), finished_at=null, http_status=null, attempts=attempts+1 where id=s.id;
      return jsonb_build_object('sendId', s.id, 'resumed', true);
    end if;
  end if;
  -- 走到這裡：沒有可沿用的（換綁了別的 LINE，或超過 LINE 重送鑰匙的期限）→ 舊的收掉、開新的一筆
  update public.leave_choice_line_sends set status='failed', finished_at=clock_timestamp()
   where case_id=c.id and case_revision=c.revision and status in ('sending','unknown');
  insert into public.leave_choice_line_sends(case_id,case_revision,send_day,status,message,recipient_fp,requested_by)
  values(c.id,c.revision,v_day,'sending',
    public.fn_leave_choice_line_text(coalesce(nullif(btrim(e.name_en),''),e.name), c.year, c.status), v_fp, v_actor)
  returning id into v_id;
  return jsonb_build_object('sendId', v_id, 'resumed', false);
end $f$;

-- ── ③ 收件人與文字（只有 Edge Function 的 service_role）───────────────────────
create function public.fn_leave_choice_line_payload(p_send uuid)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','public','pg_temp' as $f$
declare s public.leave_choice_line_sends%rowtype; v_to text; v_ok boolean;
begin
  if coalesce((select auth.role()),'') <> 'service_role' then raise exception 'LEAVE.FORBIDDEN'; end if;
  select * into s from public.leave_choice_line_sends where id=p_send;
  if not found or s.status <> 'sending' then return jsonb_build_object('go',false); end if;
  select e.line_user_id, (c.revision = s.case_revision and c.status in ('pending','returned') and md5(e.line_user_id) = s.recipient_fp)
    into v_to, v_ok
    from public.leave_choice_cases c join public.employees e on e.id=c.emp_id where c.id=s.case_id;
  if v_ok is not true then return jsonb_build_object('go',false); end if;
  return jsonb_build_object('go',true,'to',v_to,'text',s.message);
end $f$;

-- ── ④ 記結果。已經是 sent 的不會被晚到的結果改掉 ───────────────────────────────
create function public.fn_leave_choice_line_finish(p_send uuid, p_result text, p_http integer)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','public','pg_temp' as $f$
declare v_status text;
begin
  if coalesce((select auth.role()),'') <> 'service_role' then raise exception 'LEAVE.FORBIDDEN'; end if;
  if p_result is null or p_result not in ('sent','failed','unknown') then raise exception 'LEAVE.BAD_ARGS'; end if;
  update public.leave_choice_line_sends set status=p_result, http_status=p_http, finished_at=clock_timestamp()
   where id=p_send and (status='sending' or (status='unknown' and p_result='sent'));
  select status into v_status from public.leave_choice_line_sends where id=p_send;
  return jsonb_build_object('status',v_status);
end $f$;

revoke all on function public.fn_leave_choice_line_text(text,integer,text)      from public, anon, authenticated, service_role;
revoke all on function public.fn_leave_choice_line_status(integer)              from public, anon, authenticated, service_role;
revoke all on function public.fn_leave_choice_line_claim(text,integer)          from public, anon, authenticated, service_role;
revoke all on function public.fn_leave_choice_line_payload(uuid)                from public, anon, authenticated, service_role;
revoke all on function public.fn_leave_choice_line_finish(uuid,text,integer)    from public, anon, authenticated, service_role;
grant execute on function public.fn_leave_choice_line_status(integer)           to authenticated;
grant execute on function public.fn_leave_choice_line_claim(text,integer)       to authenticated;
grant execute on function public.fn_leave_choice_line_payload(uuid)             to service_role;
grant execute on function public.fn_leave_choice_line_finish(uuid,text,integer) to service_role;

commit;
