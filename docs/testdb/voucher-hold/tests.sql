-- 折抵券預留＋原子結帳：資料庫行為測試（測試庫 kucvxpjatptfckhlxptj 專用；尚未在測試庫執行）
-- ⚠ 禁止在正式庫執行。整個腳本在「單一外層交易」內，最後一律 ROLLBACK：假資料、模式切換、證據列全部不留下。
-- 設計：每個測項用 vh_assert(名稱, 條件) 或 vh_expect(名稱, 預期錯誤碼, SQL)；**任何一項失敗就 RAISE，整個腳本中止並回滾**
-- （不再「寫進結果表、最後看一眼」）。JWT 與夾具都在同一個外層交易內，不會「下一個交易就失效」。
-- 本機已用 pglite 以同樣情境跑過（tests/voucherholdpgtest.js，結構是 local_schema_stub.sql 的最小結構）；本檔是同一組情境的測試庫版，
-- 需要在真實結構與資料上驗收。並行（兩條連線）與中途故障（暫時觸發器）無法放進單一腳本，列在檔尾的人工步驟。
begin;

create or replace function pg_temp.vh_as(p_uid uuid) returns void language plpgsql as $f$
begin perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, false); end $f$;
create or replace function pg_temp.vh_assert(p_name text, p_ok boolean) returns void language plpgsql as $f$
begin
  if p_ok is not true then raise exception 'TEST FAIL: %', p_name; end if;
  raise notice 'PASS: %', p_name;
end $f$;
create or replace function pg_temp.vh_expect(p_name text, p_code text, p_sql text) returns void language plpgsql as $f$
declare v_msg text;
begin
  begin
    execute p_sql;
  exception when others then
    v_msg := sqlerrm;
  end;
  if v_msg is null then raise exception 'TEST FAIL: % —— 預期 % 卻成功', p_name, p_code; end if;
  if position(p_code in v_msg) = 0 then raise exception 'TEST FAIL: % —— 預期 % 實際 %', p_name, p_code, left(v_msg, 200); end if;
  raise notice 'PASS: % （%）', p_name, left(v_msg, 80);
end $f$;

-- ── 身分與夾具 ──
do $setup$
declare v_admin uuid; v_ptt text;
begin
  select auth_id into v_admin from public.employees where role = 'admin' and coalesce(status,'active') = 'active' and auth_id is not null limit 1;
  if v_admin is null then raise exception '測試需要一位有 auth_id 的在職管理員'; end if;
  perform set_config('vht.admin', v_admin::text, false);
  select id into v_ptt from public.ticket_types where category::text = '私人教練' and id not like 'tt-discount-%' limit 1;
  if v_ptt is null then raise exception '找不到私人教練票種'; end if;
  perform set_config('vht.ptt', v_ptt, false);
  perform pg_temp.vh_as(v_admin);
  update public.grant_flow_state set mode = 'enforce' where id = 1;
  insert into public.members(id, name, phone, credit_balance) values
    ('VHT-M1','VHT 一','0900000901',0), ('VHT-M2','VHT 二','0900000902',3000), ('VHT-M3','VHT 三','0900000903',0);
  insert into public.member_tickets(id, member_id, ticket_type_id, plan_name, source, sessions_total, sessions_remaining, status) values
    ('VHT-V1','VHT-M1','tt-discount-pt300','VHT 折抵券','lottery',2,2,'usable'),
    ('VHT-V2','VHT-M2','tt-discount-pt300','VHT 折抵券','lottery',3,3,'usable'),
    ('VHT-V3','VHT-M3','tt-discount-pt300','VHT 折抵券','lottery',2,2,'usable');
end $setup$;

create or replace function pg_temp.vh_pay(p_mem text, p jsonb default '{}') returns jsonb language sql as $f$
  select jsonb_build_object('member_id', p_mem, 'plan', jsonb_build_object('ticket_type_id', current_setting('vht.ptt'), 'name', 'VHT 方案', 'valid_days', 90),
    'total', 12, 'unitPrice', 1000, 'listPrice', 12000, 'dealAmount', 12000, 'paidAmount', 12000, 'voucherN', 0, 'voucherAmt', 0, 'method', 'cash',
    'isInstall', false, 'unlocked', 12, 'installment', null, 'installCount', 1, 'creditUse', 0, 'payment_status', 'paid', 'sale_kind', 'new', 'note', 'VHT',
    'firstAmount', 12000) || p $f$;
create or replace function pg_temp.vh_req(p_id text, p_mem text, p_pay jsonb, p_contract text default null) returns jsonb language sql as $f$
  select jsonb_build_object('id', p_id, 'member_id', p_mem, 'member_name', 'x', 'plan_name', 'VHT', 'sessions', 12, 'amount', (p_pay->>'paidAmount')::numeric,
    'payload', p_pay, 'contract_id', p_contract, 'sign_type', 'undecided', 'requested_by', 'vht') $f$;

-- T1 預留：替換（缺陷 1）、一券兩單、本單替換只排除自身一次
do $t1$ declare r jsonb;
begin
  perform pg_temp.vh_as(current_setting('vht.admin')::uuid);
  perform public.fn_grant_request_put('vht-op-0001', pg_temp.vh_req('VHT-R1','VHT-M1', pg_temp.vh_pay('VHT-M1','{"voucherN":1,"voucherAmt":300,"paidAmount":11700}')), 1, 'tt-discount-pt300');
  perform public.fn_grant_request_put('vht-op-0002', pg_temp.vh_req('VHT-R1','VHT-M1', pg_temp.vh_pay('VHT-M1','{"voucherN":2,"voucherAmt":600,"paidAmount":11400}')), 2, 'tt-discount-pt300');
  perform pg_temp.vh_assert('T1a 同單同券 1→2 替換成功（缺陷1：舊版被證據守門擋）',
    (select count(*) from public.voucher_holds where request_id='VHT-R1' and status='active' and qty=2 and gen=2) = 1
    and (select count(*) from public.voucher_holds where request_id='VHT-R1' and status='released' and gen=1) = 1);
  perform pg_temp.vh_expect('T1b released 不可改回 active（證據保護仍在）','EVIDENCE_IMMUTABLE', $q$update public.voucher_holds set status='active' where request_id='VHT-R1' and status='released'$q$);
  perform public.fn_grant_request_put('vht-op-0003', pg_temp.vh_req('VHT-R1','VHT-M1', pg_temp.vh_pay('VHT-M1','{"voucherN":1,"voucherAmt":300,"paidAmount":11700}')), 1, 'tt-discount-pt300');
  perform pg_temp.vh_assert('T1c 再改回 1（第三世代）；任何時刻只有一列 active',
    (select count(*) from public.voucher_holds where request_id='VHT-R1' and status='active') = 1);
  perform pg_temp.vh_expect('T1d 餘額 2、已有他單預留 1、新單要 2 → HELD','VOUCHER.HELD',
    format($q$select public.fn_grant_request_put('vht-op-0004', %L::jsonb, 2, 'tt-discount-pt300')$q$,
      pg_temp.vh_req('VHT-R9','VHT-M1', pg_temp.vh_pay('VHT-M1','{"voucherN":2,"voucherAmt":600,"paidAmount":11400}'))::text));
  perform public.fn_grant_request_put('vht-op-0005', pg_temp.vh_req('VHT-R1','VHT-M1', pg_temp.vh_pay('VHT-M1','{"voucherN":2,"voucherAmt":600,"paidAmount":11400}')), 2, 'tt-discount-pt300');
  perform pg_temp.vh_assert('T1e 本單替換只排除自身一次（同單自己 1→2 允許）',
    (select coalesce(sum(qty),0) from public.voucher_holds where request_id='VHT-R1' and status='active') = 2);
end $t1$;

-- T2 取消只釋放；已取消重送＝重放
do $t2$ begin
  perform public.fn_grant_request_cancel('vht-op-0010','VHT-R1','測試');
  perform pg_temp.vh_assert('T2a 取消後預留全部 released', not exists (select 1 from public.voucher_holds where request_id='VHT-R1' and status='active'));
  perform public.fn_grant_request_cancel('vht-op-0011','VHT-R1','重送');
  perform pg_temp.vh_assert('T2b 取消重送為重放（不報錯）', true);
end $t2$;

-- T3 簽署條件鎖定、結帳以資料庫保存內容為準、優惠規則在後端、重放、證據不可改
do $t3$ declare p jsonb; p2 jsonb; r jsonb; r2 jsonb;
begin
  insert into public.contracts(id, member_id, amount, signed_at, sign_type) values ('VHT-C1','VHT-M2',11700,null,'undecided');
  p := pg_temp.vh_pay('VHT-M2','{"voucherN":1,"voucherAmt":300,"paidAmount":11700}');
  perform public.fn_grant_request_put('vht-op-0020', pg_temp.vh_req('VHT-R3','VHT-M2', p, 'VHT-C1'), 1, 'tt-discount-pt300');
  perform public.fn_grant_request_set_sign('VHT-R3','paper','紙本');
  perform pg_temp.vh_assert('T3a 送簽鎖定簽署條件快照', (select signed_snapshot is not null from public.ticket_grant_requests where id='VHT-R3'));
  perform pg_temp.vh_expect('T3b 送簽後 put 不能改金額／折抵','GRANT.SIGNED_LOCKED',
    format($q$select public.fn_grant_request_put('vht-op-0021', %L::jsonb, 0, null)$q$, pg_temp.vh_req('VHT-R3','VHT-M2', pg_temp.vh_pay('VHT-M2','{"dealAmount":6000,"paidAmount":6000}'), 'VHT-C1')::text));
  p2 := p || '{"method":"transfer","note":"改匯款"}';
  perform public.fn_grant_request_put('vht-op-0022', pg_temp.vh_req('VHT-R3','VHT-M2', p2, 'VHT-C1'), 1, 'tt-discount-pt300');
  perform pg_temp.vh_assert('T3c 送簽後仍可改付款方式／備註', (select payload->>'method' from public.ticket_grant_requests where id='VHT-R3') = 'transfer');
  update public.contracts set signed_at = now() where id='VHT-C1';
  perform pg_temp.vh_expect('T3d 結帳內容與資料庫保存的不一致 → PAYLOAD_MISMATCH','GRANT.PAYLOAD_MISMATCH',
    format($q$select public.fn_grant_checkout('vht-op-0023','VHT-R3', %L::jsonb)$q$, (p2 || '{"dealAmount":11000,"paidAmount":10700}')::text));
  perform pg_temp.vh_expect('T3e 教練課每 4 堂 1 張：4 堂折 2 張 → VOUCHER_RULE','GRANT.VOUCHER_RULE',
    format($q$select public.fn_grant_request_put('vht-op-0024', %L::jsonb, 2, 'tt-discount-pt300')$q$,
      pg_temp.vh_req('VHT-R4','VHT-M2', pg_temp.vh_pay('VHT-M2','{"total":4,"unlocked":4,"dealAmount":4000,"paidAmount":3400,"firstAmount":4000,"voucherN":2,"voucherAmt":600}'))::text));
  perform pg_temp.vh_expect('T3f $500 折 3 張（吸收不了）→ 拒絕','GRANT.',
    format($q$select public.fn_grant_request_put('vht-op-0025', %L::jsonb, 3, 'tt-discount-pt300')$q$,
      pg_temp.vh_req('VHT-R5','VHT-M2', pg_temp.vh_pay('VHT-M2','{"dealAmount":500,"paidAmount":0,"firstAmount":500,"voucherN":3,"voucherAmt":900}'))::text));
  r := public.fn_grant_checkout('vht-op-0026','VHT-R3', p2);
  perform pg_temp.vh_assert('T3g 結帳成功：票、預留 consumed、單據 issued、券 3→2',
    (r->>'ok')::boolean and (select status from public.ticket_grant_requests where id='VHT-R3')='issued'
    and exists (select 1 from public.voucher_holds where request_id='VHT-R3' and status='consumed')
    and (select sessions_remaining from public.member_tickets where id='VHT-V2')=2);
  r2 := public.fn_grant_checkout('vht-op-0027','VHT-R3', p2);
  perform pg_temp.vh_assert('T3h 回應遺失後換新 op＝回同一張票', (r2->>'replayed')::boolean and r2->>'ticket_id' = r->>'ticket_id');
  perform pg_temp.vh_expect('T3i 同 op 不同內容 → OP_CONFLICT','GRANT.OP_CONFLICT',
    format($q$select public.fn_grant_checkout('vht-op-0026','VHT-R3', %L::jsonb)$q$, (p2 || '{"dealAmount":3300,"paidAmount":3000}')::text));
  perform pg_temp.vh_expect('T3j 帶 gop 的帳本不可改','GRANT.EVIDENCE_IMMUTABLE', $q$update public.ticket_logs set note = 'x' where note like '%｜gop:vht-op-0026%'$q$);
  perform pg_temp.vh_expect('T3k 結帳紀錄不可改','GRANT.EVIDENCE_IMMUTABLE', $q$update public.grant_ops set actor='x' where op_id='vht-op-0026'$q$);
  perform pg_temp.vh_expect('T3l 結帳紀錄不可刪','GRANT.EVIDENCE_IMMUTABLE', $q$delete from public.grant_ops where op_id='vht-op-0026'$q$);
end $t3$;

-- T4 無單直接發放逐券分配（缺陷 7）
do $t4$ begin
  insert into public.members(id, name, phone) values ('VHT-M4','VHT 四','0900000904');
  insert into public.member_tickets(id, member_id, ticket_type_id, plan_name, source, sessions_total, sessions_remaining, status, expire_date) values
    ('VHT-VA','VHT-M4','tt-discount-pt300','券','lottery',1,1,'usable','2030-01-01'),
    ('VHT-VB','VHT-M4','tt-discount-pt300','券','lottery',1,1,'usable','2031-01-01');
  perform public.fn_grant_request_put('vht-op-0030', pg_temp.vh_req('VHT-R6','VHT-M4', pg_temp.vh_pay('VHT-M4','{"voucherN":1,"voucherAmt":300,"paidAmount":11700}')), 1, 'tt-discount-pt300');
  perform public.fn_grant_checkout('vht-op-0031', null, pg_temp.vh_pay('VHT-M4','{"voucherN":1,"voucherAmt":300,"paidAmount":11700}'));
  perform pg_temp.vh_assert('T4a 直接發放扣未預留的 VB，VA 仍保留（缺陷7：舊版扣到 VA 後被恆等式整筆拒絕）',
    (select sessions_remaining from public.member_tickets where id='VHT-VA')=1 and (select sessions_remaining from public.member_tickets where id='VHT-VB')=0);
  perform pg_temp.vh_expect('T4b 再直接用 1 張：可用量 0 → INSUFFICIENT','VOUCHER.INSUFFICIENT',
    format($q$select public.fn_grant_checkout('vht-op-0032', null, %L::jsonb)$q$, pg_temp.vh_pay('VHT-M4','{"voucherN":1,"voucherAmt":300,"paidAmount":11700}')::text));
end $t4$;

-- T5 精確退回：資格（缺陷 2）、精確退券與儲值金、重送不重退
do $t5$ declare r jsonb; v_cred numeric;
begin
  insert into public.members(id, name, phone, credit_balance) values ('VHT-M5','VHT 五','0900000905',3000);
  insert into public.member_tickets(id, member_id, ticket_type_id, plan_name, source, sessions_total, sessions_remaining, status) values ('VHT-V5','VHT-M5','tt-discount-pt300','券','lottery',2,2,'usable');
  perform public.fn_grant_checkout('vht-op-0040', null, pg_temp.vh_pay('VHT-M5','{"voucherN":1,"voucherAmt":300,"paidAmount":11700,"creditUse":1000}'));
  insert into public.bookings(id, ticket_id, status, date, start_time) values ('VHT-BK1','TK-vht-op-0040','booked', public.fn_tk_today(), '10:00');   -- 線上 bookings.date／start_time 必填
  perform pg_temp.vh_expect('T5a 票有未取消預約 → TICKET_USED（缺陷2：舊版可退）','GRANT.TICKET_USED', $q$select public.fn_grant_undo('vht-undo-0001','vht-op-0040')$q$);
  perform pg_temp.vh_assert('T5b 拒絕時整筆不變：券 1、儲值金 2000、票未退',
    (select sessions_remaining from public.member_tickets where id='VHT-V5')=1 and (select credit_balance from public.members where id='VHT-M5')=2000
    and (select status::text from public.member_tickets where id='TK-vht-op-0040')='usable');
  update public.bookings set status='cancelled' where id='VHT-BK1';
  update public.member_tickets set sessions_remaining = sessions_remaining - 1 where id='TK-vht-op-0040';
  perform pg_temp.vh_expect('T5c 餘額已被使用 → TICKET_USED','GRANT.TICKET_USED', $q$select public.fn_grant_undo('vht-undo-0002','vht-op-0040')$q$);
  update public.member_tickets set sessions_remaining = sessions_total where id='TK-vht-op-0040';
  r := public.fn_grant_undo('vht-undo-0003','vht-op-0040');
  perform pg_temp.vh_assert('T5d 完全未使用才能退回：精確退券 1 張、還儲值金 1000、票 refunded',
    (r->>'ok')::boolean and (select sessions_remaining from public.member_tickets where id='VHT-V5')=2
    and (select credit_balance from public.members where id='VHT-M5')=3000 and (select status::text from public.member_tickets where id='TK-vht-op-0040')='refunded');
  r := public.fn_grant_undo('vht-undo-0004','vht-op-0040');
  perform pg_temp.vh_assert('T5e 重送退回＝重放，券與儲值金不再增加', (r->>'replayed')::boolean and (select sessions_remaining from public.member_tickets where id='VHT-V5')=2 and (select credit_balance from public.members where id='VHT-M5')=3000);
  perform pg_temp.vh_expect('T5f 退回紀錄不可改','GRANT.EVIDENCE_IMMUTABLE', $q$update public.grant_undos set actor='x'$q$);
end $t5$;

-- T6 發票：輸入不可變、認領唯一、逾時 unknown、退回先後
do $t6$ declare r jsonb; c1 jsonb; c2 jsonb; inp jsonb;
begin
  insert into public.members(id, name, phone) values ('VHT-M6','VHT 六','0900000906');
  r := public.fn_grant_checkout('vht-op-0050', null, pg_temp.vh_pay('VHT-M6','{"inv":{"mode":"email","email":"a@x.com","carrierNum":"/AAA"}}'));
  perform pg_temp.vh_assert('T6a 需要發票且登記工作', (r->>'invoice_needed')::boolean and r->'jobs'->>'invoice'='pending');
  perform public.fn_grant_checkout('vht-op-0050', null, pg_temp.vh_pay('VHT-M6','{"inv":{"mode":"email","email":"EVIL@x.com","carrierNum":"/BBB"}}'));
  inp := public.fn_grant_op_input('vht-op-0050');
  perform pg_temp.vh_assert('T6b 回應遺失後重送換了載具：保存的仍是首次的輸入（缺陷5）', inp->'inv'->>'email'='a@x.com' and inp->'inv'->>'carrierNum'='/AAA');
  perform pg_temp.vh_expect('T6c 發票輸入不可改','GRANT.EVIDENCE_IMMUTABLE', $q$update public.grant_invoice_inputs set inv='{}'$q$);
  c1 := public.fn_grant_job_claim('vht-op-0050','invoice'); c2 := public.fn_grant_job_claim('vht-op-0050','invoice');
  perform pg_temp.vh_assert('T6d 認領唯一', (c1->>'claimed')::boolean and not (c2->>'claimed')::boolean and c2->>'reason'='BUSY');
  perform pg_temp.vh_expect('T6e 已認領（外部可能已開始）→ 禁止退回','GRANT.INVOICE_UNSETTLED', $q$select public.fn_grant_undo('vht-undo-0010','vht-op-0050')$q$);
  update public.grant_jobs set lease_until = now() - interval '1 minute' where op_id='vht-op-0050' and kind='invoice';
  c1 := public.fn_grant_job_claim('vht-op-0050','invoice');
  perform pg_temp.vh_assert('T6f 租約逾時→unknown，不自動重做', c1->>'reason'='UNKNOWN_NEEDS_MANUAL' and (select state from public.grant_jobs where op_id='vht-op-0050' and kind='invoice')='unknown');
  perform public.fn_grant_job_resolve('vht-op-0050','invoice','not_issued','測試：綠界查無');
  perform pg_temp.vh_assert('T6g 人工核對「查無」才回到 pending', (select state from public.grant_jobs where op_id='vht-op-0050' and kind='invoice')='pending');
end $t6$;

-- T7 守門（authenticated 直接寫入）與暫停；結束一律回滾
do $t7$ begin
  perform pg_temp.vh_as(current_setting('vht.admin')::uuid);
  set local role authenticated;
  perform pg_temp.vh_expect('T7a 直接建待審核單被擋','GRANT.USE_RPC', $q$insert into public.ticket_grant_requests(id,member_id,status,payload) values ('VHT-RX','VHT-M1','pending','{}')$q$);
  perform pg_temp.vh_expect('T7b 直接改折抵券張數被擋','GRANT.USE_RPC', $q$update public.member_tickets set sessions_remaining = 0 where id='VHT-V3'$q$);
  perform pg_temp.vh_expect('T7c 直接建私人教練購買型票被擋','GRANT.USE_RPC',
    format($q$insert into public.member_tickets(id,member_id,ticket_type_id,source,sessions_total,sessions_remaining,status) values ('VHT-TX','VHT-M1',%L,'purchase',1,1,'usable')$q$, current_setting('vht.ptt')));
  perform pg_temp.vh_expect('T7d 直接刪除結帳的購買紀錄被擋','GRANT.USE_RPC', $q$delete from public.purchases where id = 'PUR-vht-op-0026'$q$);
  perform pg_temp.vh_expect('T7e 直接改受保護欄位（status）被擋','GRANT.USE_RPC', $q$update public.ticket_grant_requests set status='cancelled' where id='VHT-R3'$q$);
  perform pg_temp.vh_expect('T7f 新表對 authenticated 沒有寫入權限','permission denied', $q$update public.grant_ops set actor='z'$q$);
  reset role;
  update public.grant_flow_state set mode = 'paused' where id = 1;
  set local role authenticated;
  perform pg_temp.vh_expect('T7g paused：直接改單據被擋','GRANT.PAUSED', $q$update public.ticket_grant_requests set note='y' where id='VHT-R3'$q$);
  reset role;
  perform pg_temp.vh_expect('T7h paused：新 RPC 暫停','GRANT.PAUSED', $q$select public.fn_grant_request_cancel('vht-op-0060','VHT-R3','x')$q$);
  update public.grant_flow_state set mode = 'enforce' where id = 1;
end $t7$;

-- T8 既有二參數取消入口的銜接（舊 SECURITY DEFINER 入口不得繞過暫停或預留釋放；原函式不可被刪）
do $t8$
declare v_before text;
begin
  select status into v_before from public.ticket_grant_requests where id='VHT-R3';
  perform pg_temp.vh_assert('T8a 二參數（原有）與三參數（新）並存，沒有刪原函式', (select count(*) from pg_proc where pronamespace='public'::regnamespace and proname='fn_grant_request_cancel') = 2
    and to_regprocedure('public.fn_grant_request_cancel(text,text)') is not null);
  perform pg_temp.vh_assert('T8b 套用前的原版 md5 已記錄（供回復逐字還原）', (select cancel2_orig_md5 from public.grant_flow_state where id=1) = '3e543e2e28154f31e97822619cd4099d');
  perform pg_temp.vh_assert('T8c core 任何角色（含 authenticated／anon／service_role）都不能直接執行',
    not has_function_privilege('authenticated','public.fn_grant_request_cancel_core(text,text)','execute')
    and not has_function_privilege('anon','public.fn_grant_request_cancel_core(text,text)','execute')
    and not has_function_privilege('service_role','public.fn_grant_request_cancel_core(text,text)','execute'));
  perform pg_temp.vh_as(current_setting('vht.admin')::uuid);
  set local role authenticated;
  perform pg_temp.vh_expect('T8d enforce：舊二參數入口一律拒絕','GRANT.USE_RPC', $q$select public.fn_grant_request_cancel('VHT-R3','x')$q$);
  reset role;
  update public.grant_flow_state set mode = 'paused' where id = 1;
  set local role authenticated;
  perform pg_temp.vh_expect('T8e paused：舊二參數入口拒絕','GRANT.PAUSED', $q$select public.fn_grant_request_cancel('VHT-R3','x')$q$);
  reset role;
  perform pg_temp.vh_assert('T8f 兩次拒絕後單據狀態不變（沒被舊入口動到）', (select status from public.ticket_grant_requests where id='VHT-R3') is not distinct from v_before);
  update public.grant_flow_state set mode = 'enforce' where id = 1;
end $t8$;

-- 全部通過才會走到這裡；一律回滾（不留任何假資料、不留證據列、不改模式）
rollback;

-- ── 人工步驟（未自動化，需兩條連線或暫時物件；需在測試庫逐項執行並記錄）──
-- P1 並行搶券：連線 A：begin; select public.fn_grant_request_put('p1a', <單X>, 2, 'tt-discount-pt300'); select pg_sleep(5); commit;
--                連線 B（1 秒後）：select public.fn_grant_request_put('p1b', <單Y>, 2, 'tt-discount-pt300'); → 等鎖後應回 VOUCHER.HELD。
-- P2 並行結帳×結帳（同單、不同 op）→ 一張票、另一個重放。  P3 取消×結帳同單 → 兩種先後都一致。
-- P4 直接發放（無單）兩個不同 op 同時扣同會員的券 → 總扣用 ≤ 可用量。
-- P5 認領×退回（缺陷6 的真並行）：連線 A：begin; select public.fn_grant_job_claim('<op>','invoice'); select pg_sleep(5); commit;
--                連線 B（1 秒後）：select public.fn_grant_undo('<undo>','<op>'); → 必須等 A 提交後得 INVOICE_UNSETTLED（不可得到「已取消工作並退款」）。
-- P6 中止故障：對 member_tickets／ticket_logs／members／purchases／contracts／ticket_grant_requests／grant_jobs／grant_invoice_inputs 各建臨時
--    before insert/update 觸發器 raise exception，逐一呼叫 fn_grant_checkout；每次都應整筆回滾（券、預留 active、帳、單據不變）。
-- P7 死結：交叉順序呼叫 put／checkout／cancel／undo／adjust／backfill，並與既有 fn_contract_adopt_holds 同時進行。
-- P8 舊流程以 authenticated 模擬：核准／存檔／取消／整筆退回快取列寫回 → 皆被 G1／G3／G5 擋下。
-- P9 抽獎共存（需先依 lottery-deps/README_共存驗收.md 安裝抽獎相依）：enforce 下用櫃台身分各呼叫一次 fn_lottery_award（pt300）與 fn_lottery_fix；
--    對「已被待結帳單預留」的抽獎折抵券呼叫 fn_lottery_fix 改類型 → 必須得到 VOUCHER.HELD 且券類型、預留、lottery_ops 原樣（本機已驗；測試庫要用真結構再驗一次）。
-- P10 抽獎折抵券被本案結帳扣用（直接發放 voucherN=1）；先到先扣；其餘券不動。
-- P11 兩個回復方向：先回復本案（抽獎仍可登記）、先回復抽獎（本案守門仍在）；每次回復後以 snapshot_readonly.sql 比對預期。
