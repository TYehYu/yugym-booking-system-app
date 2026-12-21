-- 只給測試庫：PR #7 真機點驗（本輪識別碼 pr7rd-r4-20261221）。會提交、留著給真機點；點驗完先跑 preview_cleanup_test.sql，再跑 cleanup_test.sql。
-- 做的事：
--   1. 建本輪紀錄 _vwh_rd_run、本輪預約 ID 清單 _vwh_rd_ids（兩張都不開放給 anon/authenticated）。
--   2. 在 bookings 加一個只記錄的觸發器：點驗期間新增的預約，若日期是 2026-12-29、或由兩個測試帳號建立，就把 ID 記進本輪清單。不改任何欄位。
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
  if to_regclass('public._vwh_rd_run') is not null then raise exception '已經有本輪紀錄 _vwh_rd_run，不重跑'; end if;
  select array_agg(id order by email) into v_uids from auth.users where email in ('fd@staff.yugym.local','0900000001@member.yugym.local');
  if coalesce(array_length(v_uids,1),0)<>2 then raise exception '找不到兩個測試帳號'; end if;
  v_adopt := to_regclass('public._vwh_rd_state') is not null;

  create table public._vwh_rd_run(run_id text primary key, started_at timestamptz not null, seed_ids text[] not null,
    tester_uids uuid[] not null, tickets jsonb not null, venues jsonb not null, closed_at timestamptz);
  create table public._vwh_rd_ids(run_id text not null references public._vwh_rd_run(run_id), booking_id text not null,
    how text not null, at timestamptz not null default now(), primary key(run_id, booking_id));
  revoke all on public._vwh_rd_run, public._vwh_rd_ids from public, anon, authenticated;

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

-- 只記錄、不改值：點驗期間新增的預約 ID 記進本輪清單
create or replace function public.fn_pr7rd_capture() returns trigger language plpgsql security definer set search_path to 'public','pg_catalog' as $f$
declare r record;
begin
  select run_id, tester_uids into r from public._vwh_rd_run where closed_at is null order by started_at desc limit 1;
  if r.run_id is not null and (new.date = '2026-12-29' or auth.uid() = any(r.tester_uids)) then
    insert into public._vwh_rd_ids(run_id, booking_id, how) values (r.run_id, new.id, 'insert') on conflict do nothing;
  end if;
  return null;
end $f$;
revoke all on function public.fn_pr7rd_capture() from public, anon, authenticated;
create trigger trg_pr7rd_capture after insert on public.bookings for each row execute function public.fn_pr7rd_capture();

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
  select array_agg(booking_id order by booking_id) into ids from public._vwh_rd_ids where run_id=v_run;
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
