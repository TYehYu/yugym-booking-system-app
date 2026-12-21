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
select ok((current_setting('t.pa')::jsonb->'counts'->>'review')::int = 3, '待核對 3 筆（只預約、未到場、來源不明）');
select ok(not exists(select 1 from jsonb_array_elements(current_setting('t.pa')::jsonb->'items') i
  where i->>'ticket_id' in ('zzt-end-before','zzt-start-after','zzt-norem','zzt-refund','zzs-revoked','zzs-bought')), '邊界外、無剩餘、退費、回收、購買點數都不在名單');
select ok(exists(select 1 from jsonb_array_elements(current_setting('t.pa')::jsonb->'items') i
  where i->>'ticket_id'='zzs-booked' and i->>'bucket'='review'), '只預約未到場的贈點列待核對');
select ok(current_setting('t.pa')::jsonb->'blocked_by' = 'null'::jsonb, 'A 沒有更早未處理的場次');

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
select ok((select count(*) from ticket_logs where action='adjust' and delta=0 and note like '店休展延：%')=(select count(*) from closure_extensions), '每張都有操作紀錄');
select ok((select count(*) from bookings where status::text<>'booked' and id='zzb-booked')=0, '既有預約沒動');
select ok(t_err(format($$select fn_closure_save(%L,'planned','改','2027-01-10','2027-01-14')$$, current_setting('t.a')))='CLOSURE.LOCKED', '已展延的場次不能再改');
