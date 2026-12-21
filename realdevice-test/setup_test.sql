-- 只給測試庫：PR #7 真機點驗（本輪識別碼 pr7rd-r4-20261221）。會提交、留著給真機點；點驗完先跑 preview_cleanup_test.sql，再跑 cleanup_test.sql。
-- 做的事：
--   1. 建本輪紀錄 _vwh_rd_run、可清理清單 _vwh_rd_ids、待核對清單 _vwh_rd_candidates（都不開放給 anon/authenticated）。
--   2. 可清理清單只收三種：本輪放的 14 筆占位（seed）、新增時備註帶本輪標記 PR7RD-R4 的預約（marker）、有人用 approve_test.sql 核准的確切 ID（approved）。
--      bookings 上的觸發器只做記錄、不改欄位：備註帶標記 → 進可清理清單；12/29 或兩個測試帳號新增的其他預約 → 只進待核對清單，清理不會刪。
--   這支可以重跑：本輪已存在時不重放資料，只更新函式和觸發器。
--   3. 加 fn_pr7rd_marker()：候選頁開啟時呼叫，回傳本輪識別碼。只有測試庫有這個函式，叫得到才代表實際連的是測試庫。
--   4. 放 12/29 占位課 13 筆、舊課沒台號 1 筆；場地表補 multi、group；會員自主訓練票改 5 堂、效期 2027-01-31。
--      每張票、每個場地改之前與改之後的整列都存進本輪紀錄，清理時用來核對有沒有被別人動過。
-- 若測試庫已經有舊版準備腳本留下的 _vwh_rd_state（12/21 06:11 那一包），這支只接手那份資料：核對 14 筆占位 ID 和兩張票的值都對，才建本輪紀錄，不重放資料。
do $t$
declare
  v_run constant text := 'pr7rd-r4-20261221';
  v_seed constant text[] := array['zzrd-1030-m3','zzrd-1100-m1','zzrd-1100-m2','zzrd-1200-m1','zzrd-1200-m3','zzrd-1300-m2','zzrd-1330-m3',
    'zzrd-1400-g1','zzrd-1400-m1','zzrd-1400-m2','zzrd-1400-t1','zzrd-1400-t2','zzrd-1630-m1','zzrd-old-1800'];
  v_uids uuid[];
  v_adopt boolean;
  v_orig jsonb := '{}'::jsonb;
  v_vadd jsonb;
  s jsonb;
begin
  if (select md5(system_identifier::text) from pg_control_system())<>'dd3f15b319b142c234259b5746560bc2' then raise exception 'TEST_ONLY'; end if;
  if to_regclass('public._vwh_rd_run') is not null then
    -- 本輪已存在：舊版（c383f0c）自動記進可清理清單的非占位 ID 一律搬到待核對清單
    create table if not exists public._vwh_rd_candidates(run_id text not null references public._vwh_rd_run(run_id), booking_id text not null,
      why text not null, at timestamptz not null default now(), primary key(run_id, booking_id));
    revoke all on public._vwh_rd_candidates from public, anon, authenticated;
    insert into public._vwh_rd_candidates(run_id, booking_id, why, at) select run_id, booking_id, '舊版自動記錄', at from public._vwh_rd_ids where how='insert' on conflict do nothing;
    delete from public._vwh_rd_ids where how='insert';
    raise notice '本輪 % 已存在，只更新函式與觸發器', v_run;
    return;
  end if;
  select array_agg(id order by email) into v_uids from auth.users where email in ('fd@staff.yugym.local','0900000001@member.yugym.local');
  if coalesce(array_length(v_uids,1),0)<>2 then raise exception '找不到兩個測試帳號'; end if;
  v_adopt := to_regclass('public._vwh_rd_state') is not null;

  create table public._vwh_rd_run(run_id text primary key, started_at timestamptz not null, seed_ids text[] not null,
    tester_uids uuid[] not null, tickets jsonb not null, venues jsonb not null, closed_at timestamptz);
  create table public._vwh_rd_ids(run_id text not null references public._vwh_rd_run(run_id), booking_id text not null,
    how text not null, at timestamptz not null default now(), primary key(run_id, booking_id));
  create table public._vwh_rd_candidates(run_id text not null references public._vwh_rd_run(run_id), booking_id text not null,
    why text not null, at timestamptz not null default now(), primary key(run_id, booking_id));
  revoke all on public._vwh_rd_run, public._vwh_rd_ids, public._vwh_rd_candidates from public, anon, authenticated;

  if v_adopt then
    -- 接手舊準備腳本：資料必須和當時放的一模一樣，點驗還沒開始
    if (select count(*) from bookings where id = any(v_seed)) <> 14 or exists (select 1 from bookings where date='2026-12-29' and not (id = any(v_seed))) then
      raise exception '12/29 的預約和當時放的 14 筆不一樣，停止'; end if;
    select v into s from public._vwh_rd_state where k='tk_self'; v_orig := v_orig || jsonb_build_object('TK-19f7aa9231bf8ff', s);
    select v into s from public._vwh_rd_state where k='tk_pt';   v_orig := v_orig || jsonb_build_object('TK-mrudybzs5af0', s);
    select v into v_vadd from public._vwh_rd_state where k='venues_added';
    if (select sessions_remaining||'/'||expire_date from member_tickets where id='TK-19f7aa9231bf8ff') <> '5/2027-01-31'
       or (select sessions_remaining||'/'||expire_date from member_tickets where id='TK-mrudybzs5af0') <> '7/2027-01-17'
       or (select count(*) from ticket_logs where ticket_id in ('TK-19f7aa9231bf8ff','TK-mrudybzs5af0') and created_at >= '2026-12-21 06:11:14+00') > 0 then
      raise exception '兩張測試票和準備當時不一樣（或已有新的扣堂紀錄），停止'; end if;
  else
    if exists (select 1 from bookings where date='2026-12-29') then raise exception '2026-12-29 已有資料，停止'; end if;
    v_orig := jsonb_build_object('TK-19f7aa9231bf8ff',(select to_jsonb(t) from member_tickets t where id='TK-19f7aa9231bf8ff'),
                                 'TK-mrudybzs5af0',  (select to_jsonb(t) from member_tickets t where id='TK-mrudybzs5af0'));
    select coalesce(to_jsonb(array_agg(x)),'[]'::jsonb) into v_vadd from unnest(array['multi','group']) x where not exists (select 1 from venues where id=x);
    insert into venues(id,name,capacity,categories,active,sort_order) values
      ('multi','史密斯訓練架',3,'["私人教練","體驗"]'::jsonb,true,1),
      ('group','團課教室',1,'["小班肌力"]'::jsonb,true,3)
    on conflict (id) do nothing;
    update member_tickets set expire_date='2027-01-31', sessions_remaining=5 where id='TK-19f7aa9231bf8ff';
    insert into bookings(id,member_id,coach_id,category,date,start_time,duration,status,venue_unit,note,created_at) values
      ('zzrd-1100-m1',null,'e_admin','私人教練','2026-12-29','11:00',60,'booked','multi_1','真機點驗占位',now()),
      ('zzrd-1100-m2',null,'e_admin','私人教練','2026-12-29','11:00',60,'booked','multi_2','真機點驗占位',now()),
      ('zzrd-1030-m3',null,'e_admin','私人教練','2026-12-29','10:30',60,'booked','multi_3','真機點驗占位',now()),
      ('zzrd-1400-m1',null,'e_admin','私人教練','2026-12-29','14:00',60,'booked','multi_1','真機點驗占位',now()),
      ('zzrd-1400-m2',null,'e_admin','私人教練','2026-12-29','14:00',60,'booked','multi_2','真機點驗占位',now()),
      ('zzrd-1330-m3',null,'e_admin','私人教練','2026-12-29','13:30',60,'booked','multi_3','真機點驗占位',now()),
      ('zzrd-1400-g1',null,'e_admin','小班肌力','2026-12-29','14:00',60,'booked','group_1','真機點驗占位',now()),
      ('zzrd-1400-t1',null,'e_admin','自主訓練','2026-12-29','14:00',60,'booked','treadmill_1','真機點驗占位',now()),
      ('zzrd-1400-t2',null,'e_admin','自主訓練','2026-12-29','14:00',60,'booked','treadmill_2','真機點驗占位',now()),
      ('zzrd-1630-m1',null,'e_admin','私人教練','2026-12-29','16:30',60,'booked','multi_1','真機點驗占位',now()),
      ('zzrd-1200-m1',null,'e_admin','私人教練','2026-12-29','12:00',60,'booked','multi_1','真機點驗占位',now()),
      ('zzrd-1200-m3',null,'e_admin','私人教練','2026-12-29','12:00',60,'booked','multi_3','真機點驗占位',now()),
      ('zzrd-1300-m2',null,'e_admin','私人教練','2026-12-29','13:00',60,'booked','multi_2','真機點驗占位',now());
    alter table bookings disable trigger trg_bookings_venue_whole_hour;
    insert into bookings(id,member_id,coach_id,category,date,start_time,duration,status,venue_unit,note,created_at) values
      ('zzrd-old-1800','m_reg','e_coach','私人教練','2026-12-29','18:00',60,'booked',null,'舊課沒台號（真機點驗）',now());
    alter table bookings enable trigger trg_bookings_venue_whole_hour;
  end if;

  insert into public._vwh_rd_run(run_id, started_at, seed_ids, tester_uids, tickets, venues) values (v_run, now(), v_seed, v_uids,
    jsonb_build_object(
      'TK-19f7aa9231bf8ff', jsonb_build_object('before', v_orig->'TK-19f7aa9231bf8ff', 'after_setup', (select to_jsonb(t) from member_tickets t where id='TK-19f7aa9231bf8ff')),
      'TK-mrudybzs5af0',   jsonb_build_object('before', v_orig->'TK-mrudybzs5af0',   'after_setup', (select to_jsonb(t) from member_tickets t where id='TK-mrudybzs5af0'))),
    jsonb_build_object('added', v_vadd, 'after_setup', (select jsonb_object_agg(id, to_jsonb(v)) from venues v where id in ('multi','group'))));
  insert into public._vwh_rd_ids(run_id, booking_id, how) select v_run, x, 'seed' from unnest(v_seed) x;
  if v_adopt then drop table public._vwh_rd_state; end if;
end $t$;

-- 只記錄、不改值：備註帶本輪標記的新預約進可清理清單；其他 12/29 或測試帳號的新預約只進待核對清單
create or replace function public.fn_pr7rd_capture() returns trigger language plpgsql security definer set search_path to 'public','pg_catalog' as $f$
declare r record;
begin
  select run_id, tester_uids into r from public._vwh_rd_run where closed_at is null order by started_at desc limit 1;
  if r.run_id is null then return null; end if;
  if coalesce(new.note,'') like '%PR7RD-R4%' then
    insert into public._vwh_rd_ids(run_id, booking_id, how) values (r.run_id, new.id, 'marker') on conflict do nothing;
  elsif new.date = '2026-12-29' or auth.uid() = any(r.tester_uids) then
    insert into public._vwh_rd_candidates(run_id, booking_id, why) values (r.run_id, new.id, case when new.date='2026-12-29' then '12/29 新增' else '測試帳號新增' end) on conflict do nothing;
  end if;
  return null;
end $f$;
revoke all on function public.fn_pr7rd_capture() from public, anon, authenticated;
drop trigger if exists trg_pr7rd_capture on public.bookings;
create trigger trg_pr7rd_capture after insert on public.bookings for each row execute function public.fn_pr7rd_capture();

-- 共用的逐筆重查：可清理清單裡每個 ID 都要過，不過就列為問題（清理會整支停下）
-- 占位：日期、時間、台號、備註和放的時候一樣；其他：本輪開始後才建立、會員是一般會員、用到的票只有兩張測試票
create or replace function public.fn_pr7rd_recheck(p_id text, p_how text) returns text language plpgsql stable security definer set search_path to 'public','pg_catalog' as $f$
declare b bookings; r public._vwh_rd_run; bad text;
begin
  select * into r from public._vwh_rd_run where closed_at is null order by started_at desc limit 1;
  select * into b from bookings where id=p_id;
  if b.id is null then return null; end if;   -- 已經不在，不用刪
  if p_how='seed' then
    if b.id not like 'zzrd-%' or coalesce(b.note,'') not in ('真機點驗占位','舊課沒台號（真機點驗）') then return '占位 '||p_id||' 被改過'; end if;
    return null;
  end if;
  if b.created_at < r.started_at then return p_id||' 在本輪開始前就建立'; end if;
  if coalesce(b.member_id,'') <> 'm_reg' then return p_id||' 不是一般會員的預約（'||coalesce(b.member_id,'無會員')||'）'; end if;
  if b.ticket_id is not null and b.ticket_id not in ('TK-19f7aa9231bf8ff','TK-mrudybzs5af0') then return p_id||' 用了測試票以外的票 '||b.ticket_id; end if;
  select string_agg(distinct l.ticket_id, ',') into bad from ticket_logs l where l.booking_id=p_id and l.ticket_id not in ('TK-19f7aa9231bf8ff','TK-mrudybzs5af0');
  if bad is not null then return p_id||' 有測試票以外的扣堂紀錄 '||bad; end if;
  return null;
end $f$;
revoke all on function public.fn_pr7rd_recheck(text, text) from public, anon, authenticated;

-- 人工核准：把核對過的確切 ID 放進可清理清單。每個 ID 都要先過逐筆重查，有一個不過整批不收
create or replace function public.fn_pr7rd_approve(p_ids text[]) returns table(預約 text, 結果 text) language plpgsql security definer set search_path to 'public','pg_catalog' as $f$
declare v_run text; i text; e text;
begin
  if (select md5(system_identifier::text) from pg_control_system())<>'dd3f15b319b142c234259b5746560bc2' then raise exception 'TEST_ONLY'; end if;
  select run_id into v_run from public._vwh_rd_run where closed_at is null order by started_at desc limit 1;
  if v_run is null then raise exception '沒有未結束的本輪'; end if;
  foreach i in array p_ids loop
    if not exists (select 1 from bookings where id=i) then raise exception '找不到預約 %，整批不收', i; end if;
    e := public.fn_pr7rd_recheck(i, 'approved');
    if e is not null then raise exception '% ，整批不收', e; end if;
  end loop;
  foreach i in array p_ids loop
    insert into public._vwh_rd_ids(run_id, booking_id, how) values (v_run, i, 'approved') on conflict do nothing;
    預約 := i; 結果 := '已核准入清單'; return next;
  end loop;
end $f$;
revoke all on function public.fn_pr7rd_approve(text[]) from public, anon, authenticated;

-- 候選頁用來確認實際連線：只有測試庫有，回傳本輪識別碼
create or replace function public.fn_pr7rd_marker() returns jsonb language sql stable security definer set search_path to 'public','pg_catalog' as $f$
  select jsonb_build_object('project','yugym-sprint3-test','run_id',(select run_id from public._vwh_rd_run where closed_at is null order by started_at desc limit 1))
$f$;
revoke all on function public.fn_pr7rd_marker() from public;
grant execute on function public.fn_pr7rd_marker() to anon, authenticated;

select run_id, started_at, array_length(seed_ids,1) 占位筆數, (select count(*) from public._vwh_rd_ids) 清單筆數 from public._vwh_rd_run;

-- 清理用：p_apply=false 只列出會做什麼（preview_cleanup_test.sql），p_apply=true 才動手（cleanup_test.sql）。
-- 只碰本輪清單裡的預約 ID 和它們的扣堂紀錄；票券只在「現在的值＝準備後的值＋本輪扣堂紀錄的增減、而且沒有別人的紀錄或其他欄位變動」時才放回準備前的值，否則整支停下。
create or replace function public.fn_pr7rd_cleanup(p_apply boolean) returns table(項目 text, 內容 text) language plpgsql security definer set search_path to 'public','pg_catalog' as $f$
declare
  v_run constant text := 'pr7rd-r4-20261221';
  r public._vwh_rd_run; ids text[]; k text; t jsonb; cur jsonb; aft jsonb; bef jsonb; d int; o int; cols text; vid text; problems text[] := '{}';
begin
  if (select md5(system_identifier::text) from pg_control_system())<>'dd3f15b319b142c234259b5746560bc2' then raise exception 'TEST_ONLY'; end if;
  select * into r from public._vwh_rd_run where run_id=v_run and closed_at is null;
  if r.run_id is null then raise exception '找不到未結束的本輪 %', v_run; end if;
  if p_apply then
    -- 鎖定：清理期間清單、兩張票、清單裡的預約和扣堂紀錄都不能再被改
    lock table public._vwh_rd_ids in share row exclusive mode;
    lock table public.ticket_logs in share row exclusive mode;
    perform 1 from member_tickets where id in ('TK-19f7aa9231bf8ff','TK-mrudybzs5af0') for update;
    perform 1 from bookings where id in (select booking_id from public._vwh_rd_ids where run_id=v_run) for update;
  end if;
  select array_agg(booking_id order by booking_id) into ids from public._vwh_rd_ids where run_id=v_run;
  for k in select e from (select public.fn_pr7rd_recheck(booking_id, how) e from public._vwh_rd_ids where run_id=v_run) x where e is not null loop
    problems := problems || k; 項目:='重查不過，停'; 內容:=k; return next; end loop;
  for k in select c.booking_id||' '||c.why||coalesce(' '||b.date||' '||b.start_time||' '||coalesce(b.member_id,'-'),'（已不在）') from public._vwh_rd_candidates c left join bookings b on b.id=c.booking_id
             where c.run_id=v_run and not exists (select 1 from public._vwh_rd_ids i where i.run_id=v_run and i.booking_id=c.booking_id) loop
    項目:='待核對（沒核准，不刪）'; 內容:=k; return next; end loop;
  for k in select b.id||' '||b.date||' '||b.start_time||' '||coalesce(b.venue_unit,'(場地未記錄)')||' '||b.status::text||' 來源:'||i.how
             from public._vwh_rd_ids i join bookings b on b.id=i.booking_id where i.run_id=v_run order by b.date,b.start_time,b.id loop
    項目:='刪預約'; 內容:=k; return next; end loop;
  for k in select l.id||' 票 '||l.ticket_id||' 預約 '||l.booking_id||' '||l.action::text||' '||l.delta from ticket_logs l where l.booking_id = any(ids) order by l.created_at loop
    項目:='刪扣堂紀錄'; 內容:=k; return next; end loop;
  for k in select id||' '||start_time||' '||coalesce(venue_unit,'-') from bookings where date='2026-12-29' and not (id = any(ids)) loop
    項目:='不動（不在本輪清單）'; 內容:=k; return next; end loop;
  for k, t in select * from jsonb_each(r.tickets) loop
    select to_jsonb(m) into cur from member_tickets m where m.id=k; aft:=t->'after_setup'; bef:=t->'before';
    select coalesce(sum(delta),0) into d from ticket_logs where ticket_id=k and booking_id = any(ids);
    select count(*) into o from ticket_logs where ticket_id=k and created_at >= r.started_at and (booking_id is null or not (booking_id = any(ids)));
    select string_agg(e.key, ',') into cols from jsonb_each(aft) e where e.key not in ('sessions_remaining','status','activated_at') and (cur->e.key) is distinct from e.value;
    if cur is null or o>0 or cols is not null or (cur->>'sessions_remaining')::int <> (aft->>'sessions_remaining')::int + d then
      problems := problems || format('%s：現在 %s 堂，準備後 %s 堂、本輪增減 %s；別人的紀錄 %s 筆；其他欄位變動 %s', k, cur->>'sessions_remaining', aft->>'sessions_remaining', d, o, coalesce(cols,'無'));
      項目:='票券對不上，停'; 內容:=problems[array_length(problems,1)]; return next;
    else
      項目:='票券放回準備前'; 內容:=format('%s：%s 堂/%s → %s 堂/%s', k, cur->>'sessions_remaining', cur->>'expire_date', bef->>'sessions_remaining', bef->>'expire_date'); return next;
    end if;
  end loop;
  for vid in select jsonb_array_elements_text(r.venues->'added') loop
    if (select to_jsonb(v) from venues v where v.id=vid) is distinct from (r.venues->'after_setup'->vid) then
      problems := problems || format('場地 %s 在準備後被改過', vid); 項目:='場地對不上，停'; 內容:=vid; return next;
    elsif exists (select 1 from bookings b where not (b.id = any(ids)) and (b.venue_unit = vid or b.venue_unit like vid||'\_%')) then
      項目:='場地保留（還有本輪以外的預約用到）'; 內容:=vid; return next;
    else
      項目:='場地拿掉（本輪補的）'; 內容:=vid; return next;
    end if;
  end loop;
  if not p_apply then return; end if;
  if array_length(problems,1) > 0 then raise exception '停止清理，什麼都沒動：%', array_to_string(problems,'；'); end if;
  delete from ticket_logs where booking_id = any(ids);
  delete from bookings where id = any(ids);
  for k, t in select * from jsonb_each(r.tickets) loop
    bef:=t->'before';
    update member_tickets set sessions_remaining=(bef->>'sessions_remaining')::int, expire_date=(bef->>'expire_date')::date,
      status=(bef->>'status')::ticket_status, activated_at=(bef->>'activated_at')::timestamptz where id=k;
  end loop;
  delete from venues v where v.id in (select jsonb_array_elements_text(r.venues->'added'))
    and not exists (select 1 from bookings b where b.venue_unit = v.id or b.venue_unit like v.id||'\_%');
  update public._vwh_rd_run set closed_at=now() where run_id=v_run;
  項目:='完成'; 內容:='本輪已結束'; return next;
end $f$;
revoke all on function public.fn_pr7rd_cleanup(boolean) from public, anon, authenticated;
