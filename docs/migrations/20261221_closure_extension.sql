/* ══ 店休與展延（2026-12-21 使用者需求）═══════════════════════════════════
   「休館批次展延」：主管／管理員在桌機（班表 → 店休與展延）和手機（右上選單）
   設定店休，另外預覽、確認後才把票券到期日延 7 天。臨時停課併進來、用同一套展延規則。

   ⚠ 兩個動作分開：
     ・fn_closure_save   只存店休日期（不取消預約、不退券、不展延）
     ・fn_closure_preview 只讀，列出會延哪些票、哪些待人工核對
     ・fn_closure_confirm 真正展延；名單或權限跟預覽時不一樣就整筆不寫（STALE）
   ⚠ 每一場店休對同一張票只延一次 7 天：closure_extensions (closure_id, ticket_id) 唯一。
   ⚠ 兩人同時送、重按、換裝置：確認時先鎖該場店休那一列，已展延過就回「已完成」；
     同一個 op_id 重送回原結果（closure_ops），不會再延一次。
   ⚠ 斷線沒收到回應：前端只呼叫 fn_closure_op_result 查原操作，不自動重送。
   ⚠ 只改 member_tickets.expire_date，不改狀態（過期狀態的票列待人工核對，不自動救回），
     不改堂數、點數、收款、退費資格（extended_from 是「已展延不得退費」旗標，刻意不寫）、
     既有預約或個別展延規則。每張寫一筆 ticket_logs（adjust, delta 0）。
   ⚠ 權限：預覽與確認都重查。要在職（status 不是 inactive）、未被 HR08 擋，
     且是管理員或主管（role='coach' 且 is_manager）。已停用主管開著舊頁也確認不了。
   ⚠ 日期一律用台灣日期；起訖日都算。
*/

-- ① 建表
create table if not exists public.closure_periods (
  id text primary key,
  kind text not null default 'planned' check (kind in ('planned','emergency')),
  title text not null,
  start_date date not null,
  end_date date not null,
  status text not null default 'scheduled' check (status in ('scheduled','extended','cancelled')),
  note text,
  created_by text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  extended_at timestamptz,
  extended_by text,
  ext_op_id uuid,
  check (end_date >= start_date),
  /* Dot 第三次複驗：兩個主管同時新增重疊店休，要在資料庫擋（不是只靠函式先查再寫）。 */
  constraint closure_periods_no_overlap exclude using gist
    (daterange(start_date, end_date, '[]') with &&) where (status <> 'cancelled')
);

create table if not exists public.closure_extensions (
  id bigint generated always as identity primary key,
  closure_id text not null references public.closure_periods(id),
  ticket_id text not null,
  kind text not null check (kind in ('course','self_batch')),
  from_date date not null,
  to_date date not null,
  op_id uuid not null,
  actor text,
  created_at timestamptz not null default now(),
  unique (closure_id, ticket_id)
);
create index if not exists closure_extensions_ticket_idx on public.closure_extensions(ticket_id);

/* 防重紀錄（Dot 第四次複驗）：一張票、一個停課日一列。臨時停課（fn_cday_extend）和店休（fn_closure_confirm）
   兩條路都在同一筆交易裡「先鎖票、再佔這一列、再改效期、再寫帳」（Dot 第五次複驗：鎖定順序兩邊一致、票照 id 由小到大）；佔不到＝那天已經延過。
   主鍵就是互斥：兩邊同時送出時，後到的等前一筆交易結束，接著撞主鍵、跳過（或整筆 STALE）。
   寫帳失敗時這一列跟著一起退回，下次重按才會延，而且只延一次。 */
create table if not exists public.closure_day_marks (
  ticket_id text not null,
  day date not null,
  source text not null check (source in ('emergency','planned','legacy')),
  closure_id text,
  created_at timestamptz not null default now(),
  primary key (ticket_id, day)
);

create table if not exists public.closure_ops (
  op_id uuid primary key,
  closure_id text not null references public.closure_periods(id),
  actor text,
  result jsonb not null,
  created_at timestamptz not null default now()
);
create index if not exists closure_ops_closure_idx on public.closure_ops(closure_id);

-- ② RLS
alter table public.closure_periods enable row level security;
alter table public.closure_extensions enable row level security;
alter table public.closure_ops enable row level security;
alter table public.closure_day_marks enable row level security;

-- ③ GRANT（2026/10/30 之後新表一定要寫）
grant select, insert, update, delete on public.closure_periods to authenticated;
grant select, insert, update, delete on public.closure_periods to service_role;
grant select, insert, update, delete on public.closure_extensions to authenticated;
grant select, insert, update, delete on public.closure_extensions to service_role;
grant select, insert, update, delete on public.closure_ops to authenticated;
grant select, insert, update, delete on public.closure_ops to service_role;
grant select, insert, update, delete on public.closure_day_marks to authenticated;
grant select, insert, update, delete on public.closure_day_marks to service_role;

-- 權限判斷（預覽、確認、存檔都用這一支）
create or replace function public.fn_closure_can_manage()
returns boolean language sql stable security definer
set search_path to 'public','pg_temp' as $$
  select (not hr08.caller_blocked()) and exists(
    select 1 from employees e
     where e.auth_id = auth.uid()
       and e.status is distinct from 'inactive'
       and (e.role = 'admin' or (e.role = 'coach' and coalesce(e.is_manager,false))));
$$;

-- ④ Policy：只讀給主管以上；寫入一律走下面的 security definer 函式（沒有寫入 policy）
drop policy if exists closure_periods_read on public.closure_periods;
create policy closure_periods_read on public.closure_periods for select using (fn_closure_can_manage());
drop policy if exists closure_extensions_read on public.closure_extensions;
create policy closure_extensions_read on public.closure_extensions for select using (fn_closure_can_manage());
drop policy if exists closure_ops_read on public.closure_ops;
create policy closure_ops_read on public.closure_ops for select using (fn_closure_can_manage());
drop policy if exists closure_day_marks_read on public.closure_day_marks;
create policy closure_day_marks_read on public.closure_day_marks for select using (fn_closure_can_manage());

create or replace function public.fn_closure_tw_today()
returns date language sql stable set search_path to 'public','pg_temp' as $$
  select (now() at time zone 'Asia/Taipei')::date;
$$;

/* 候選名單（內部用）。bucket：extend＝會延、review＝待人工核對、skip＝規則上不延（只計數）。
   2026-12-21 Dot 複驗後收斂（白名單，不是黑名單）：
   ・課程券只自動延「購買的教練課（私人教練）、團課（小班肌力）」。
     運動按摩、場租、體驗、補課券、贈送／抽獎／匯入等其他來源、其他票種 → 待人工核對。
   ・自主訓練只延簽到贈點批次：發點那堂確實到場（checked_in／completed、有簽到時間、非 no_show）、
     這一批確實有發點帳（ticket_logs 有這張票的 grant，delta>0）、未回收、仍有剩餘；每批分開。
     購買的點數不延（skip）。
   ・只收 status='usable' 的票。已是過期狀態的票不自動救回 → 待人工核對（不改狀態）。
   ・防重規則（跟臨時停課共用）：一張票、一個停課日只延一次。這段店休裡任何一天在 closure_day_marks
     已有一列（臨時停課、別場店休或遷移前的舊停課紀錄）→ bucket 'already'，這一場不再延。
   有效期：expire_date >= 店休起日，且（start_date／purchase_date 沒填，或不晚於店休迄日）。 */
create or replace function public.fn_closure_candidates(p_start date, p_end date)
returns table(ticket_id text, member_id text, kind text, bucket text, reason text,
              from_date date, to_date date, category text, plan_name text, sessions_remaining int)
language sql stable security definer set search_path to 'public','pg_temp' as $$
  with base as (
    select mt.*, tt.category::text as cat, b.status::text as bk_status,
           b.reward_issued as bk_reward, b.no_show as bk_no_show, (b.id is not null) as bk_found,
           (b.checked_in_at is not null) as bk_ci,
           exists(select 1 from ticket_logs l where l.ticket_id = mt.id and l.action = 'grant' and l.delta > 0) as has_grant_log,
           (select min(d.day) from closure_day_marks d
             where d.ticket_id = mt.id and d.day between p_start and p_end) as emerg_day
      from member_tickets mt
      left join ticket_types tt on tt.id = mt.ticket_type_id
      left join bookings b on b.id = mt.source_booking_id
     where mt.expire_date is not null
       and mt.expire_date >= p_start
       and coalesce(mt.start_date, mt.purchase_date, p_start) <= p_end
       and coalesce(mt.sessions_remaining,0) > 0
       and mt.status::text in ('usable','expired')
       and not (mt.source is not distinct from 'checkin_grant' and mt.source_type is not distinct from 'checkin_revoked')
  ), cls as (
    select base.*,
      case
        when emerg_day is not null then 'already:'||to_char(emerg_day,'FMMM/FMDD')||' 已延過'
        when source = 'checkin_grant' then
          case
            when source_type is distinct from 'checkin' then 'review:贈點來源不明'
            when not bk_found then 'review:找不到發點的那堂課'
            when bk_status not in ('checked_in','completed') or coalesce(bk_no_show,false) or not bk_ci
              then 'review:發點的那堂課沒有到場紀錄'
            when not has_grant_log then 'review:這一批沒有發點帳'
            when status::text <> 'usable' then 'review:已是過期狀態，不自動恢復'
            else 'extend:self_batch'
          end
        when cat = '自主訓練' then 'skip:購買的自主訓練點數（只延贈點批次）'
        when cat is null then 'review:票種不明'
        when cat not in ('私人教練','小班肌力') then 'review:'||cat||'先不自動延'
        when source is distinct from 'purchase' then 'review:'||case source when 'makeup' then '補課券' when 'comp' then '贈送票' when 'lottery' then '抽獎票' when 'import' then '匯入票' else coalesce(source,'來源不明') end||'先不自動延'
        when status::text <> 'usable' then 'review:已是過期狀態，不自動恢復'
        else 'extend:course'
      end as cls
      from base
  )
  select id, member_id,
         case when cls = 'extend:self_batch' or source = 'checkin_grant' then 'self_batch' else 'course' end,
         split_part(cls, ':', 1),
         case when cls like 'extend:%' then null else split_part(cls, ':', 2) end,
         expire_date, expire_date + 7, cat, plan_name, sessions_remaining
    from cls;
$$;
revoke all on function public.fn_closure_candidates(date,date) from public, anon, authenticated;

create or replace function public.fn_closure_hash(p_id text)
returns text language sql stable security definer set search_path to 'public','pg_temp' as $$
  select md5(coalesce(c.start_date::text,'')||'|'||coalesce(c.end_date::text,'')||'|'||c.status||'|'||
         coalesce((select string_agg(x.ticket_id||':'||x.bucket||':'||x.from_date||':'||x.kind, ',' order by x.ticket_id)
                     from fn_closure_candidates(c.start_date, c.end_date) x
                    where x.bucket in ('extend','review','already')),''))
    from closure_periods c where c.id = p_id;
$$;
revoke all on function public.fn_closure_hash(text) from public, anon, authenticated;

-- 列表（含每場已展延張數）
create or replace function public.fn_closure_list()
returns jsonb language plpgsql stable security definer set search_path to 'public','pg_temp' as $$
begin
  if not fn_closure_can_manage() then raise exception 'CLOSURE.FORBIDDEN'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id',c.id,'kind',c.kind,'title',c.title,'start_date',c.start_date,'end_date',c.end_date,
      'status',c.status,'note',c.note,'updated_at',c.updated_at,'extended_at',c.extended_at,
      'extended_count',(select count(*) from closure_extensions e where e.closure_id=c.id))
      order by c.start_date, c.created_at)
    from closure_periods c where c.status <> 'cancelled'), '[]'::jsonb);
end $$;

/* 存店休（新增或修改）。只存日期，不碰預約與票券。
   已展延的場次不能改（改了就對不上當初延的名單）。日期不能和其他場重疊。
   臨時停課（kind=emergency）那天若已在某一場店休裡，直接回那一場，不另開一場（避免同一天延兩次）。 */
create or replace function public.fn_closure_save(p_id text, p_kind text, p_title text,
  p_start date, p_end date, p_note text default null)
returns jsonb language plpgsql security definer set search_path to 'public','pg_temp' as $$
declare v_emp text := current_employee_id(); v_id text; v_old closure_periods; v_hit closure_periods;
begin
  if not fn_closure_can_manage() then raise exception 'CLOSURE.FORBIDDEN'; end if;
  if p_start is null or p_end is null or p_end < p_start then raise exception 'CLOSURE.BAD_DATES'; end if;
  if coalesce(trim(p_title),'') = '' then raise exception 'CLOSURE.NO_TITLE'; end if;
  if coalesce(p_kind,'planned') not in ('planned','emergency') then raise exception 'CLOSURE.BAD_KIND'; end if;
  /* 同時存檔排隊：第二個人等第一個人做完，再看得到對方那一場，回 OVERLAP 而不是撞約束。
     約束（closure_periods_no_overlap）是最後一道：繞過這支直接寫也擋得住。 */
  perform pg_advisory_xact_lock(hashtext('closure_periods'));
  if p_id is not null then
    select * into v_old from closure_periods where id = p_id for update;
    if not found then raise exception 'CLOSURE.NOT_FOUND'; end if;
    if v_old.status <> 'scheduled' then raise exception 'CLOSURE.LOCKED'; end if;
  end if;
  select * into v_hit from closure_periods c
   where c.status <> 'cancelled' and c.id is distinct from p_id
     and daterange(c.start_date, c.end_date, '[]') && daterange(p_start, p_end, '[]')
   order by c.start_date limit 1;
  if found then
    if p_id is null and p_kind = 'emergency' and v_hit.start_date <= p_start and v_hit.end_date >= p_end then
      return jsonb_build_object('ok',true,'id',v_hit.id,'reused',true,'title',v_hit.title);
    end if;
    raise exception 'CLOSURE.OVERLAP:%', v_hit.title;
  end if;
  if p_id is null then
    v_id := 'CL-'||to_char(now() at time zone 'Asia/Taipei','YYMMDDHH24MISS')||'-'||substr(md5(random()::text),1,6);
    insert into closure_periods(id,kind,title,start_date,end_date,note,created_by)
    values (v_id, coalesce(p_kind,'planned'), trim(p_title), p_start, p_end, p_note, v_emp);
  else
    v_id := p_id;
    update closure_periods set title=trim(p_title), start_date=p_start, end_date=p_end,
           note=p_note, updated_at=now() where id = p_id;
  end if;
  return jsonb_build_object('ok',true,'id',v_id,'reused',false);
exception when exclusion_violation then
  raise exception 'CLOSURE.OVERLAP:%', '另一場店休';
end $$;

create or replace function public.fn_closure_cancel(p_id text)
returns jsonb language plpgsql security definer set search_path to 'public','pg_temp' as $$
declare v closure_periods;
begin
  if not fn_closure_can_manage() then raise exception 'CLOSURE.FORBIDDEN'; end if;
  select * into v from closure_periods where id = p_id for update;
  if not found then raise exception 'CLOSURE.NOT_FOUND'; end if;
  if v.status <> 'scheduled' then raise exception 'CLOSURE.LOCKED'; end if;
  update closure_periods set status='cancelled', updated_at=now() where id = p_id;
  return jsonb_build_object('ok',true);
end $$;

-- 預覽（只讀）
create or replace function public.fn_closure_preview(p_id text)
returns jsonb language plpgsql stable security definer set search_path to 'public','pg_temp' as $$
declare c closure_periods; v_earlier closure_periods; v_items jsonb;
begin
  if not fn_closure_can_manage() then raise exception 'CLOSURE.FORBIDDEN'; end if;
  select * into c from closure_periods where id = p_id;
  if not found or c.status = 'cancelled' then raise exception 'CLOSURE.NOT_FOUND'; end if;
  if c.status = 'extended' then
    return jsonb_build_object('closure',to_jsonb(c),'done',true,
      'items',coalesce((select jsonb_agg(jsonb_build_object('ticket_id',e.ticket_id,'kind',e.kind,
          'from',e.from_date,'to',e.to_date,'member',m.name,'plan',mt.plan_name) order by m.name, e.from_date)
        from closure_extensions e left join member_tickets mt on mt.id=e.ticket_id
        left join members m on m.id=mt.member_id where e.closure_id=c.id),'[]'::jsonb));
  end if;
  select * into v_earlier from closure_periods e
   where e.status='scheduled' and e.id<>c.id and e.start_date < c.start_date
   order by e.start_date limit 1;
  select coalesce(jsonb_agg(jsonb_build_object('ticket_id',x.ticket_id,'kind',x.kind,'bucket',x.bucket,
           'reason',x.reason,'from',x.from_date,'to',x.to_date,'member',m.name,'plan',x.plan_name,
           'category',x.category,'remaining',x.sessions_remaining) order by x.bucket, m.name, x.from_date),'[]'::jsonb)
    into v_items
    from fn_closure_candidates(c.start_date, c.end_date) x left join members m on m.id = x.member_id
   where x.bucket in ('extend','review','already');
  return jsonb_build_object('closure',to_jsonb(c),'done',false,
    'hash',fn_closure_hash(c.id),
    'counts',(select jsonb_build_object(
        'course',count(*) filter (where bucket='extend' and kind='course'),
        'self_batch',count(*) filter (where bucket='extend' and kind='self_batch'),
        'review',count(*) filter (where bucket='review'),
        'already',count(*) filter (where bucket='already'),
        'skip',count(*) filter (where bucket='skip'))
       from fn_closure_candidates(c.start_date, c.end_date)),
    'cancel_incomplete', (c.kind = 'emergency' and exists(select 1 from bookings b
         where b.date between c.start_date and c.end_date and b.status::text = 'booked')),
    'blocked_by', case when v_earlier.id is null then null
       else jsonb_build_object('id',v_earlier.id,'title',v_earlier.title,
            'start_date',v_earlier.start_date,'end_date',v_earlier.end_date) end,
    'items',v_items);
end $$;

-- 確認展延
create or replace function public.fn_closure_confirm(p_id text, p_hash text, p_op_id uuid)
returns jsonb language plpgsql security definer set search_path to 'public','pg_temp' as $$
declare c closure_periods; v_prev jsonb; v_emp text; v_name text; v_n_course int := 0; v_n_self int := 0;
        v_review int; r record; v_res jsonb; v_upd int;
begin
  if not fn_closure_can_manage() then raise exception 'CLOSURE.FORBIDDEN'; end if;
  if p_op_id is null then raise exception 'CLOSURE.NO_OP'; end if;
  select * into c from closure_periods where id = p_id for update;   -- 同一場同時只有一個人在確認
  if not found then raise exception 'CLOSURE.NOT_FOUND'; end if;
  select result into v_prev from closure_ops where op_id = p_op_id;
  if found then return v_prev || jsonb_build_object('replay',true); end if;
  v_emp := current_employee_id();
  select coalesce(name,id) into v_name from employees where id = v_emp;
  if c.status = 'extended' then
    v_res := jsonb_build_object('ok',true,'already',true,'closure_id',c.id,'extended_at',c.extended_at,
             'course',(select count(*) from closure_extensions where closure_id=c.id and kind='course'),
             'self_batch',(select count(*) from closure_extensions where closure_id=c.id and kind='self_batch'));
    insert into closure_ops(op_id,closure_id,actor,result) values (p_op_id,c.id,v_emp,v_res);
    return v_res;
  end if;
  if c.status = 'cancelled' then raise exception 'CLOSURE.NOT_FOUND'; end if;
  if exists(select 1 from closure_periods e where e.status='scheduled' and e.id<>c.id and e.start_date < c.start_date) then
    raise exception 'CLOSURE.EARLIER_PENDING';
  end if;
  /* 臨時停課：那幾天還有沒取消掉的課就不能展延（Dot 複驗：取消沒成功就不能展延）。 */
  if c.kind = 'emergency' and exists(select 1 from bookings b where b.date between c.start_date and c.end_date
                                       and b.status::text = 'booked') then
    raise exception 'CLOSURE.CANCEL_INCOMPLETE';
  end if;
  /* Dot 第二次複驗：確認與寫入之間另一台把最後一點用掉，寫入也要核對。
     先把候選票照 id 由小到大全部鎖住（別人的扣點要等我們做完，或我們等它做完），鎖到之後才算 hash；
     Dot 第五次複驗：臨時停課（fn_cday_extend）也是「先鎖票、再佔防重」、照 id 由小到大，兩邊鎖的順序一致，不會互等；
     READ COMMITTED 下這一句看得到鎖之前別人已提交的變動，所以用掉的點會讓 hash 對不上 → STALE。 */
  perform 1 from member_tickets mt
   where mt.id in (select x.ticket_id from fn_closure_candidates(c.start_date, c.end_date) x where x.bucket in ('extend','review','already'))
   order by mt.id for update;
  if p_hash is distinct from fn_closure_hash(c.id) then raise exception 'CLOSURE.STALE'; end if;
  select count(*) into v_review from fn_closure_candidates(c.start_date, c.end_date) where bucket='review';
  for r in select * from fn_closure_candidates(c.start_date, c.end_date) where bucket='extend' order by ticket_id loop
    insert into closure_extensions(closure_id,ticket_id,kind,from_date,to_date,op_id,actor)
    values (c.id, r.ticket_id, r.kind, r.from_date, r.to_date, p_op_id, v_emp)
    on conflict (closure_id, ticket_id) do nothing;
    if not found then continue; end if;
    /* 先佔防重（每一天一列），再改效期、再寫帳。佔不到＝預覽之後有人（臨時停課）先延了 → 整筆 STALE。 */
    begin
      insert into closure_day_marks(ticket_id, day, source, closure_id)
      select r.ticket_id, g::date, 'planned', c.id from generate_series(c.start_date, c.end_date, interval '1 day') g;
    exception when unique_violation then
      raise exception 'CLOSURE.STALE';
    end;
    /* 只改到期日；狀態不動（Dot 複驗：過期狀態的票不自動救回，候選名單已排除）。
       條件帶原到期日與 usable：預覽後有人改過這張票就整筆停下。 */
    update member_tickets
       set expire_date = r.to_date
     where id = r.ticket_id and expire_date = r.from_date and status::text = 'usable'
       and coalesce(sessions_remaining,0) > 0;   -- 寫入當下再核對一次餘額
    get diagnostics v_upd = row_count;
    if v_upd <> 1 then raise exception 'CLOSURE.STALE'; end if;
    insert into ticket_logs(id,ticket_id,action,delta,booking_id,operator,note)
    values ('LG-CL-'||substr(md5(c.id||'|'||r.ticket_id),1,20), r.ticket_id, 'adjust', 0, null, v_name,
            (case when c.kind='emergency' then '臨時停課展延：' else '店休展延：' end)
            ||r.from_date||' → '||r.to_date||'（7 天）｜'||c.title||' '||c.start_date
            ||case when c.end_date<>c.start_date then '–'||c.end_date else '' end
            ||'｜涵蓋 '||c.start_date||'~'||c.end_date);
    if r.kind='course' then v_n_course := v_n_course+1; else v_n_self := v_n_self+1; end if;
  end loop;
  update closure_periods set status='extended', extended_at=now(), extended_by=v_emp, ext_op_id=p_op_id,
         updated_at=now() where id = c.id;
  v_res := jsonb_build_object('ok',true,'already',false,'closure_id',c.id,'course',v_n_course,
           'self_batch',v_n_self,'review',v_review,'extended_at',now());
  insert into closure_ops(op_id,closure_id,actor,result) values (p_op_id,c.id,v_emp,v_res);
  return v_res;
end $$;

-- 斷線後只查原操作結果，不重送
create or replace function public.fn_closure_op_result(p_op_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public','pg_temp' as $$
declare v jsonb;
begin
  if not fn_closure_can_manage() then raise exception 'CLOSURE.FORBIDDEN'; end if;
  select result into v from closure_ops where op_id = p_op_id;
  if found then return jsonb_build_object('found',true,'result',v); end if;
  return jsonb_build_object('found',false);
end $$;

/* 臨時停課的展延（Dot 第四次複驗）：原本在前端逐張「改效期 → 寫帳」，同時送出或寫帳失敗會重延。
   改成這一支：每張票一個子交易，「佔 closure_day_marks → 改效期 → 寫帳」三步一起成或一起退。
   計算方式照原本的 tkMgrExtTo（已過期的從今天起算；過期狀態改回 usable），帳本格式也照舊。 */
/* 臨時停課的展延（前端 _cdayRun 取消完課之後呼叫）。
   Dot 第五次複驗兩點：
   ① 鎖定順序跟店休確認（fn_closure_confirm）統一：先鎖票（member_tickets FOR UPDATE）、再佔防重（closure_day_marks）、
      再改效期、再寫帳；票一律照 id 由小到大處理。店休確認是一次把候選票照 id 由小到大鎖完才佔防重，
      所以兩邊不會各拿到對方要的那一把而互等：誰先鎖到某張票，另一邊就在那張票前面排隊，前一筆做完再接著做。
      （舊順序是「先佔防重、再鎖票」：店休已鎖住票、正要佔防重，臨時停課已佔防重、正要鎖票 → 互等。）
   ② 票是不是那次停課的，由後端自己確認，不吃前端給的清單：只延「那天被臨時停課停掉的課」用到的票——
      bookings 那天 status='cancelled'、cancel_reason 以「臨時停課」或「天災停課」開頭（與 line-closeday 同一個判準），
      單人課看 ticket_id、團課看 seat_tickets。前端給的票不在這份名單裡 → 不延，算 rejected。 */
create or replace function public.fn_cday_extend(p_date date, p_ticket_ids text[], p_days int, p_reason text)
returns jsonb language plpgsql security definer set search_path to 'public','pg_temp' as $$
declare v_tid text; t member_tickets; v_from date; v_to date; v_today date := fn_closure_tw_today();
        v_ext int := 0; v_skip int := 0; v_fail int := 0; v_rej int := 0; v_name text;
begin
  if not fn_closure_can_manage() then raise exception 'CLOSURE.FORBIDDEN'; end if;
  if p_date is null or coalesce(p_days,0) < 1 or p_days > 60 then raise exception 'CLOSURE.BAD_DAYS'; end if;
  select coalesce(name,id) into v_name from employees where id = current_employee_id();
  for v_tid in select distinct x from unnest(p_ticket_ids) x where x is not null and x <> '' order by 1 loop
    if not exists(
      select 1 from bookings b
       where b.date = p_date and b.status::text = 'cancelled'
         and (b.cancel_reason like '臨時停課%' or b.cancel_reason like '天災停課%')
         and (b.ticket_id = v_tid
              or (jsonb_typeof(b.seat_tickets) = 'object'
                  and exists(select 1 from jsonb_each_text(b.seat_tickets) s where s.value = v_tid)))) then
      v_rej := v_rej + 1;                                   -- 不是那天被臨時停課停掉的課用的票（含取消沒成功的）
      continue;
    end if;
    begin
      select * into t from member_tickets where id = v_tid for update;   -- ① 先鎖票
      if not found then raise exception 'CLOSURE.NO_TICKET'; end if;
      insert into closure_day_marks(ticket_id, day, source) values (v_tid, p_date, 'emergency');   -- 再佔防重
      v_from := coalesce(t.expire_date, v_today);
      v_to := greatest(v_from, v_today) + p_days;
      update member_tickets set expire_date = v_to,
             status = case when status::text = 'expired' then 'usable'::ticket_status else status end
       where id = v_tid;
      insert into ticket_logs(id,ticket_id,action,delta,booking_id,operator,note)
      values ('LG-CD-'||substr(md5(v_tid||'|'||p_date),1,20), v_tid, 'adjust', 0, null, v_name,
              '臨時停課展延：'||v_from||' → '||v_to||'（'||p_days||' 天）｜'||p_date||' 全館停課　'||coalesce(p_reason,''));
      v_ext := v_ext + 1;
    exception
      when unique_violation then v_skip := v_skip + 1;   -- 這張票這一天已經延過（臨時停課或店休）
      when others then v_fail := v_fail + 1;              -- 這張整個退回（含防重那一列）
    end;
  end loop;
  /* marked：這次送來的票裡，那天確實有臨時停課展延紀錄的（這次延的＋之前就延過的）。
     Dot 第六次複驗：前端只對 marked 涵蓋到的會員寫「票券效期已延長」，沒逐張確認就只通知停課。 */
  return jsonb_build_object('ok',true,'extended',v_ext,'skipped',v_skip,'failed',v_fail,'rejected',v_rej,
    'marked', coalesce((select jsonb_agg(x.ticket_id order by x.ticket_id) from (
        select distinct m.ticket_id from closure_day_marks m
         where m.day = p_date and m.source in ('emergency','legacy') and m.ticket_id = any(p_ticket_ids)) x), '[]'::jsonb));
end $$;

/* 遷移前的臨時停課／天災停課展延（只記在帳本）補進防重紀錄，之後兩條路都認得到。可重跑。 */
create or replace function public.fn_closure_backfill_marks()
returns int language plpgsql security definer set search_path to 'public','pg_temp' as $$
declare n int;
begin
  insert into closure_day_marks(ticket_id, day, source)
  select distinct l.ticket_id, (regexp_match(l.note, '｜(\d{4}-\d{2}-\d{2}) 全館停課'))[1]::date, 'legacy'
    from ticket_logs l
   where l.ticket_id is not null and l.note ~ '^(臨時停課|天災停課)展延'
     and regexp_match(l.note, '｜(\d{4}-\d{2}-\d{2}) 全館停課') is not null
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.fn_closure_backfill_marks() from public, anon, authenticated;
select public.fn_closure_backfill_marks();

revoke all on function public.fn_cday_extend(date,text[],int,text) from public, anon;
grant execute on function public.fn_cday_extend(date,text[],int,text) to authenticated;
revoke all on function public.fn_closure_list() from public, anon;
revoke all on function public.fn_closure_save(text,text,text,date,date,text) from public, anon;
revoke all on function public.fn_closure_cancel(text) from public, anon;
revoke all on function public.fn_closure_preview(text) from public, anon;
revoke all on function public.fn_closure_confirm(text,text,uuid) from public, anon;
revoke all on function public.fn_closure_op_result(uuid) from public, anon;
grant execute on function public.fn_closure_list() to authenticated;
grant execute on function public.fn_closure_save(text,text,text,date,date,text) to authenticated;
grant execute on function public.fn_closure_cancel(text) to authenticated;
grant execute on function public.fn_closure_preview(text) to authenticated;
grant execute on function public.fn_closure_confirm(text,text,uuid) to authenticated;
grant execute on function public.fn_closure_op_result(uuid) to authenticated;
grant execute on function public.fn_closure_can_manage() to authenticated;
