\set ON_ERROR_STOP on
create or replace function t_as(p text) returns void language plpgsql as $$ begin
  perform set_config('test.uid', (select auth_id::text from employees where id=p), false); end $$;
create or replace function t_err(p_sql text) returns text language plpgsql as $$ begin
  execute p_sql; return 'NO_ERROR'; exception when others then return sqlerrm; end $$;
create or replace function ok(c boolean, msg text) returns void language plpgsql as $$ begin
  if c then raise notice 'PASS %', msg; else raise exception 'FAIL %', msg; end if; end $$;
create or replace function exp(p text) returns date language sql as $$ select expire_date from member_tickets where id=p $$;

-- 建兩場店休（由設定讀取，不寫死）
select t_as('zz-mgr');
select set_config('t.a', (fn_closure_save(null,'planned','員工旅遊','2027-01-10','2027-01-13'))->>'id', false);
select set_config('t.b', (fn_closure_save(null,'planned','測試第二場','2027-01-18','2027-01-18'))->>'id', false);
select ok(t_err($$select fn_closure_save(null,'planned','重疊','2027-01-12','2027-01-15')$$) like 'CLOSURE.OVERLAP%', '店休日期不能重疊');
select ok((fn_closure_save(null,'emergency','颱風','2027-01-11','2027-01-11'))->>'id' = current_setting('t.a'), '臨時停課落在既有店休內 → 沿用同一場，不另開');

-- 權限
select t_as('zz-fd');    select ok(t_err($$select fn_closure_preview(current_setting('t.a'))$$)='CLOSURE.FORBIDDEN','櫃檯預覽被擋');
select t_as('zz-coach'); select ok(t_err($$select fn_closure_preview(current_setting('t.a'))$$)='CLOSURE.FORBIDDEN','一般教練預覽被擋');
select t_as('zz-adm');   select ok(t_err($$select fn_closure_preview(current_setting('t.a'))$$)='NO_ERROR','管理員可以預覽');

-- 預覽 A
select t_as('zz-mgr');
select set_config('t.pa', fn_closure_preview(current_setting('t.a'))::text, false);
select ok((current_setting('t.pa')::jsonb->'counts'->>'course')::int = 3, '課程券 3 張（起日當天到期、迄日當天開始、chain）');
select ok((current_setting('t.pa')::jsonb->'counts'->>'self_batch')::int = 2, '自主訓練 2 批');
select ok((current_setting('t.pa')::jsonb->'counts'->>'review')::int = 7, '待核對 7 筆（只預約、未到場、來源不明、按摩、補課券、過期狀態、沒有發點帳）');
select ok((select count(*) from jsonb_array_elements(current_setting('t.pa')::jsonb->'items') i
  where i->>'bucket'='review' and i->>'ticket_id' in ('zzt-massage','zzt-makeup','zzt-expired','zzs-nolog'))=4, '按摩、補課券、過期狀態、沒有發點帳都列待核對');
select ok(not exists(select 1 from jsonb_array_elements(current_setting('t.pa')::jsonb->'items') i
  where i->>'ticket_id' in ('zzt-end-before','zzt-start-after','zzt-norem','zzt-refund','zzs-revoked','zzs-bought')), '邊界外、無剩餘、退費、回收、購買點數都不在名單');
select ok(exists(select 1 from jsonb_array_elements(current_setting('t.pa')::jsonb->'items') i
  where i->>'ticket_id'='zzs-booked' and i->>'bucket'='review'), '只預約未到場的贈點列待核對');
select ok(current_setting('t.pa')::jsonb->'blocked_by' = 'null'::jsonb, 'A 沒有更早未處理的場次');
select ok((current_setting('t.pa')::jsonb->'counts'->>'already')::int = 1 and exists(select 1 from jsonb_array_elements(current_setting('t.pa')::jsonb->'items') i
  where i->>'ticket_id'='zzt-emerg-done' and i->>'bucket'='already'), '共用防重：1/11 已被臨時停課延過的票列「已延過」，不在會延名單');

-- 先確認 B 會被擋（要照時間順序）
select ok(t_err(format($$select fn_closure_confirm(%L,%L,gen_random_uuid())$$, current_setting('t.b'),
  fn_closure_preview(current_setting('t.b'))->>'hash'))='CLOSURE.EARLIER_PENDING', 'B 要等 A 先處理');

-- 名單改變 → STALE，不寫入
insert into member_tickets(id,member_id,ticket_type_id,plan_name,start_date,expire_date,sessions_total,sessions_remaining)
  values ('zzt-new','zzm1','zz-tt-pt','新票','2026-12-01','2027-03-01',5,5);
select ok(t_err(format($$select fn_closure_confirm(%L,%L,gen_random_uuid())$$, current_setting('t.a'),
  current_setting('t.pa')::jsonb->>'hash'))='CLOSURE.STALE', '名單變了 → 停止，要重新核對');
select ok((select count(*) from closure_extensions)=0 and exp('zzt-chain')='2027-01-11', 'STALE 時什麼都沒寫');
delete from member_tickets where id='zzt-new';
/* Dot：預覽後票券變動，確認要停 */
update member_tickets set expire_date='2027-01-12' where id='zzt-end-on-start';
select ok(t_err(format($$select fn_closure_confirm(%L,%L,gen_random_uuid())$$, current_setting('t.a'),
  current_setting('t.pa')::jsonb->>'hash'))='CLOSURE.STALE', '預覽後有人改了票的到期日 → 停止');
update member_tickets set expire_date='2027-01-10' where id='zzt-end-on-start';
update member_tickets set sessions_remaining=0 where id='zzs-b2';
select ok(t_err(format($$select fn_closure_confirm(%L,%L,gen_random_uuid())$$, current_setting('t.a'),
  current_setting('t.pa')::jsonb->>'hash'))='CLOSURE.STALE', '預覽後點數用完 → 停止');
update member_tickets set sessions_remaining=1 where id='zzs-b2';
update member_tickets set status='refunded' where id='zzt-chain';
select ok(t_err(format($$select fn_closure_confirm(%L,%L,gen_random_uuid())$$, current_setting('t.a'),
  current_setting('t.pa')::jsonb->>'hash'))='CLOSURE.STALE', '預覽後票被退費 → 停止');
update member_tickets set status='usable' where id='zzt-chain';
select ok((select count(*) from closure_extensions)=0 and (select count(*) from ticket_logs where note like '店休展延%')=0, '三次停止都沒寫入');

-- 停用主管：預覽時還在職，確認前被停用
select t_as('zz-old');
select set_config('t.hold', fn_closure_preview(current_setting('t.a'))->>'hash', false);
update employees set status='inactive' where id='zz-old';
select ok(t_err(format($$select fn_closure_confirm(%L,%L,gen_random_uuid())$$, current_setting('t.a'), current_setting('t.hold')))='CLOSURE.FORBIDDEN', '已停用主管舊頁確認被擋');
update employees set status='active', is_manager=false where id='zz-old';
select ok(t_err(format($$select fn_closure_confirm(%L,%L,gen_random_uuid())$$, current_setting('t.a'), current_setting('t.hold')))='CLOSURE.FORBIDDEN', '拿掉主管身分後確認被擋');
select t_as('zz-mgr'); select set_config('test.blocked','true',false);
select ok(t_err($$select fn_closure_preview(current_setting('t.a'))$$)='CLOSURE.FORBIDDEN', 'HR08 留停擋下的主管被擋');
select set_config('test.blocked','false',false);

-- 確認 A（裝置一）
select set_config('t.op1', gen_random_uuid()::text, false);
select set_config('t.ra', fn_closure_confirm(current_setting('t.a'), current_setting('t.pa')::jsonb->>'hash', current_setting('t.op1')::uuid)::text, false);
select ok((current_setting('t.ra')::jsonb->>'course')::int=3 and (current_setting('t.ra')::jsonb->>'self_batch')::int=2, 'A 展延 3 張課程券、2 批點數');
select ok(exp('zzt-end-on-start')='2027-01-17' and exp('zzt-start-on-end')='2027-03-07', '起訖邊界：各 +7 天');
select ok(exp('zzs-b1')='2027-01-17' and exp('zzs-b2')='2027-01-18', '同人兩批點數分開延（1/10→1/17、1/11→1/18）');
select ok(exp('zzs-booked')='2027-01-11' and exp('zzs-noshow')='2027-01-12', '只預約未到場、未到場的贈點沒延');
select ok(exp('zzt-end-before')='2027-01-09' and exp('zzt-start-after')='2027-03-01', '邊界外沒延');
select ok(exp('zzt-emerg-done')='2027-01-20', '共用防重：臨時停課延過的那張，店休沒有再延');
select ok(exp('zzt-end-on-start')='2027-01-17', '共用防重：店休範圍外的舊停課紀錄（10/23）不影響');
select ok((select count(*) from closure_day_marks where ticket_id='zzt-end-on-start' and source='planned')=4, '店休展延先佔了 1/10～1/13 四天的防重紀錄');
select ok(exp('zzt-massage')='2027-02-01' and exp('zzt-makeup')='2027-01-12' and exp('zzs-nolog')='2027-01-11', '按摩、補課券、沒有發點帳的贈點沒延');
select ok(exp('zzt-expired')='2027-01-11' and (select status::text from member_tickets where id='zzt-expired')='expired', '過期狀態的票沒延、狀態沒被改回可用');

-- 重按同一個 op、換裝置再按（新 op）
select ok((fn_closure_confirm(current_setting('t.a'), current_setting('t.pa')::jsonb->>'hash', current_setting('t.op1')::uuid)->>'replay')='true', '同一個操作重送 → 回原結果');
select t_as('zz-mgr2');
select ok((fn_closure_confirm(current_setting('t.a'), 'whatever', gen_random_uuid())->>'already')='true', '另一台裝置再按 → 已完成，不再延');
select ok(exp('zzt-chain')='2027-01-18' and (select count(*) from closure_extensions where closure_id=current_setting('t.a'))=5, '同場同張只延一次');

-- 斷線後只查結果
select ok((fn_closure_op_result(current_setting('t.op1')::uuid)->>'found')='true', '查原操作結果找得到');
select ok((fn_closure_op_result(gen_random_uuid())->>'found')='false', '沒送到的操作查不到（不會自動重送）');

-- 第二場因第一場展延才符合
select set_config('t.pb', fn_closure_preview(current_setting('t.b'))::text, false);
select ok(exists(select 1 from jsonb_array_elements(current_setting('t.pb')::jsonb->'items') i where i->>'ticket_id'='zzt-chain' and i->>'bucket'='extend'), 'chain 票因 A 延到 1/18，B 納入');
select fn_closure_confirm(current_setting('t.b'), current_setting('t.pb')::jsonb->>'hash', gen_random_uuid());
select ok(exp('zzt-chain')='2027-01-25', 'chain 票 1/11 → 1/18 → 1/25');

-- 只改到期日
select ok(not exists(select 1 from member_tickets m join zz_snap s using(id) where m.sessions_remaining<>s.sessions_remaining or m.sessions_total<>s.sessions_total), '堂數、點數沒動');
select ok((select count(*) from member_tickets where extended_from is not null or no_refund)=0, '沒寫「已展延不得退費」旗標');
select ok((select count(*) from ticket_logs where action='adjust' and delta=0 and note like '%｜涵蓋 %')=(select count(*) from closure_extensions), '每張都有操作紀錄');
select ok((select count(*) from bookings where status::text<>'booked' and id='zzb-booked')=0, '既有預約沒動');
select ok(t_err(format($$select fn_closure_save(%L,'planned','改','2027-01-10','2027-01-14')$$, current_setting('t.a')))='CLOSURE.LOCKED', '已展延的場次不能再改');
/* Dot 第三次複驗：重疊店休要在資料庫擋（繞過函式直接寫也擋） */
select ok(t_err($$insert into closure_periods(id,title,start_date,end_date) values ('zz-bypass','直接寫','2027-01-12','2027-01-20')$$) like '%closure_periods_no_overlap%', '繞過函式直接寫重疊店休 → 資料庫擋下');
select ok(t_err($$insert into closure_periods(id,title,start_date,end_date,status) values ('zz-bypass2','取消的不算','2027-01-12','2027-01-20','cancelled')$$)='NO_ERROR', '已取消的場次不佔日期');
/* Dot 第四次複驗：臨時停課的展延改走 fn_cday_extend，跟店休共用 closure_day_marks */
select t_as('zz-mgr');
insert into member_tickets(id,member_id,ticket_type_id,plan_name,start_date,expire_date,sessions_total,sessions_remaining,status) values
 ('zzc-1','zzm1','zz-tt-pt','教練課','2026-12-01','2027-04-10',5,5,'usable'),
 ('zzc-2','zzm1','zz-tt-pt','教練課','2026-12-01','2027-04-10',5,5,'usable'),
 ('zzc-fail','zzm1','zz-tt-pt','教練課','2026-12-01','2027-04-10',5,5,'usable');
-- 那天被臨時停課停掉的課（後端用這份名單確認票屬於那次停課；單人課 ticket_id、團課 seat_tickets）
insert into bookings(id,member_id,date,status,ticket_id,seat_tickets,cancel_reason) values
 ('zzcb-1','zzm1','2027-04-01','cancelled','zzc-1',null,'臨時停課・颱風停課'),
 ('zzcb-2','zzm1','2027-04-01','cancelled',null,'{"s1":"zzc-2","s2":null}','臨時停課・颱風停課'),
 ('zzcb-3','zzm1','2027-04-02','cancelled','zzc-1',null,'臨時停課・停電'),
 ('zzcb-4','zzm1','2027-04-02','cancelled','zzc-fail',null,'天災停課（舊寫法）'),
 ('zzcb-5','zzm1','2027-01-12','cancelled','zzt-end-on-start',null,'臨時停課・颱風停課');
select ok((fn_cday_extend('2027-04-01', array['zzc-1','zzc-2'], 7, '颱風停課')->>'extended')::int=2 and exp('zzc-1')='2027-04-17', '臨時停課展延：佔防重、改效期、寫帳一起完成');
select ok((select count(*) from ticket_logs where ticket_id='zzc-1' and note like '臨時停課展延：2027-04-10 → 2027-04-17（7 天）｜2027-04-01 全館停課%')=1, '帳本格式照舊（舊的同日判斷、票券卡都讀得到）');
select ok((fn_cday_extend('2027-04-01', array['zzc-1','zzc-2'], 7, '颱風停課')->>'skipped')::int=2 and exp('zzc-1')='2027-04-17', '同一天重按：兩張都跳過，沒有再延');
-- 寫帳失敗：這張整個退回（含防重那一列），其他張照常；修好後重按只延一次
create function zz_fail_log() returns trigger language plpgsql as $f$ begin
  if new.ticket_id='zzc-fail' then raise exception 'disk full'; end if; return new; end $f$;
create trigger zz_fail_log before insert on ticket_logs for each row execute function zz_fail_log();
select set_config('t.r', fn_cday_extend('2027-04-02', array['zzc-1','zzc-fail'], 7, '停電')::text, false);
select ok((current_setting('t.r')::jsonb->>'failed')::int=1 and (current_setting('t.r')::jsonb->>'extended')::int=1, '寫帳失敗那張算失敗，另一張照常延');
select ok(exp('zzc-fail')='2027-04-10' and not exists(select 1 from closure_day_marks where ticket_id='zzc-fail'), '寫帳失敗：效期和防重紀錄都退回，不會半套');
select ok((current_setting('t.r')::jsonb->'marked')='["zzc-1"]'::jsonb, '回傳的 marked 只有那天確實延過的票（寫帳失敗那張不在裡面，通知就不會寫延長）');
drop trigger zz_fail_log on ticket_logs;
select ok((fn_cday_extend('2027-04-02', array['zzc-1','zzc-fail'], 7, '停電')->>'extended')::int=1 and exp('zzc-fail')='2027-04-17' and exp('zzc-1')='2027-04-24',
  '修好後重按：失敗那張延一次，已延過的那張跳過');
-- 兩條路互認
select ok((fn_cday_extend('2027-01-12', array['zzt-end-on-start'], 7, '颱風停課')->>'skipped')::int=1 and exp('zzt-end-on-start')='2027-01-17', '店休已延過的那天按臨時停課：跳過（店休 → 臨時停課）');
select set_config('t.f', (fn_closure_save(null,'planned','四月店休','2027-04-01','2027-04-03'))->>'id', false);
select ok(exists(select 1 from jsonb_array_elements(fn_closure_preview(current_setting('t.f'))->'items') i where i->>'ticket_id'='zzc-1' and i->>'bucket'='already'), '臨時停課已延過的票，店休預覽列已延過（臨時停課 → 店休）');
select ok(t_err($$select fn_cday_extend('2027-04-05', array['zzc-1'], 0, 'x')$$)='CLOSURE.BAD_DAYS', '天數 0 不收');
select t_as('zz-fd'); select ok(t_err($$select fn_cday_extend('2027-04-05', array['zzc-1'], 7, 'x')$$)='CLOSURE.FORBIDDEN', '櫃檯不能臨時停課展延'); select t_as('zz-mgr');
/* Dot 第五次複驗：票是不是那次停課的，由後端確認 */
insert into member_tickets(id,member_id,ticket_type_id,plan_name,start_date,expire_date,sessions_total,sessions_remaining) values
 ('zzc-other','zzm2','zz-tt-pt','別天的課','2026-12-01','2027-04-20',5,5),
 ('zzc-self','zzm2','zz-tt-pt','自己取消','2026-12-01','2027-04-20',5,5),
 ('zzc-left','zzm2','zz-tt-pt','取消沒成功','2026-12-01','2027-04-20',5,5),
 ('zzc-seat','zzm2','zz-tt-grp','團課名額','2026-12-01','2027-04-20',5,5);
insert into bookings(id,member_id,date,status,ticket_id,seat_tickets,cancel_reason) values
 ('zzcb-o','zzm2','2027-04-09','cancelled','zzc-other',null,'臨時停課・颱風停課'),
 ('zzcb-s','zzm2','2027-04-08','cancelled','zzc-self',null,'會員自己取消'),
 ('zzcb-l','zzm2','2027-04-08','booked','zzc-left',null,null),
 ('zzcb-g','zzm3','2027-04-08','cancelled',null,'{"a":"zzc-seat"}','臨時停課・颱風停課');
select set_config('t.rj', fn_cday_extend('2027-04-08', array['zzc-other','zzc-self','zzc-left','zzc-seat','zzc-nope'], 7, '颱風')::text, false);
select ok((current_setting('t.rj')::jsonb->>'rejected')::int=4 and (current_setting('t.rj')::jsonb->>'extended')::int=1,
  '前端給的票不在那天被臨時停課停掉的課裡 → 不延（別天的課、會員自己取消、取消沒成功、不存在的票），團課名額照延');
select ok(exp('zzc-other')='2027-04-20' and exp('zzc-self')='2027-04-20' and exp('zzc-left')='2027-04-20' and exp('zzc-seat')='2027-04-27'
  and not exists(select 1 from closure_day_marks where ticket_id in ('zzc-other','zzc-self','zzc-left')), '被擋的票效期與防重紀錄都沒動');
/* 後端仍保留臨時停課（kind=emergency）的護欄，前端這一輪沒接（Dot 第二次複驗：臨時停課照舊）。 */
/* Dot：臨時停課取消沒成功就不能展延 */
insert into bookings values ('zzb-left','zzm1','2027-02-03','booked',false,null,null);
insert into member_tickets(id,member_id,ticket_type_id,plan_name,start_date,expire_date,sessions_total,sessions_remaining)
  values ('zzt-em','zzm1','zz-tt-pt','教練課 5 堂','2026-12-01','2027-02-03',5,5);
select set_config('t.e', (fn_closure_save(null,'emergency','臨時停課・颱風停課','2027-02-03','2027-02-03'))->>'id', false);
select set_config('t.pe', fn_closure_preview(current_setting('t.e'))::text, false);
select ok((current_setting('t.pe')::jsonb->>'cancel_incomplete')='true', '臨時停課那天還有沒取消的課：預覽標出來');
select ok(t_err(format($$select fn_closure_confirm(%L,%L,gen_random_uuid())$$, current_setting('t.e'),
  current_setting('t.pe')::jsonb->>'hash'))='CLOSURE.CANCEL_INCOMPLETE', '取消沒成功 → 不能展延');
select ok(exp('zzt-em')='2027-02-03', '被擋時票沒延');
update bookings set status='cancelled' where id='zzb-left';
select fn_closure_confirm(current_setting('t.e'), fn_closure_preview(current_setting('t.e'))->>'hash', gen_random_uuid());
select ok(exp('zzt-em')='2027-02-10', '課都取消後才可以展延（2/3→2/10）');
