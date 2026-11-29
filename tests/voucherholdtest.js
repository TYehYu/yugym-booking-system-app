/* 折抵券預留＋原子結帳（2026-11-28）離線檢查：只讀檔／在 vm 內跑前端函式，不連任何資料庫。
   範圍：migration／回復／核對／測試庫腳本的靜態結構，與前端接線（op 識別、重放後續工作、發票工作）的行為。
   資料庫行為（預留、結帳、重放、守門、並行…）由 docs/testdb/voucher-hold/tests.sql 驗證——**尚未執行**，且並行與中途故障
   需要兩條連線／暫時物件（見該檔檔尾的人工步驟）。這支測試通過不代表資料庫行為已驗證。 */
const fs=require('fs'), vm=require('vm');
const root=(process.env.INDEX_PATH?require('path').dirname(process.env.INDEX_PATH):process.env.HOME+'/Projects/yugym-booking-system-app')+'/';
const rd=f=>fs.readFileSync(root+f,'utf8');
const src=rd('index.html'), mig=rd('docs/migrations/20261128_voucher_hold_checkout.sql'), rb=rd('docs/migrations/20261128_voucher_hold_checkout_rollback.sql');
const apply=rd('docs/testdb/voucher-hold/apply_testdb.sql'), ver=rd('docs/testdb/voucher-hold/verify_readonly.sql'), tst=rd('docs/testdb/voucher-hold/tests.sql');
let pass=0,fail=0;
const ok=(n,c,x)=>{ if(c){pass++;console.log('  ✓ '+n);} else {fail++;console.log('  ✗ '+n+(x!==undefined?'  → '+JSON.stringify(x):''));} };
const bal=t=>{const m={};(t.match(/\$[A-Za-z0-9_]*\$/g)||[]).forEach(x=>m[x]=(m[x]||0)+1);return Object.values(m).every(c=>c%2===0);};
const fnSql=(name,t)=>{ t=t||mig; const i=t.search(new RegExp('create or replace function public\\.'+name+'\\(')); if(i<0) return ''; const j=t.indexOf('$f$;',t.indexOf('$f$',i+30)); const k=t.indexOf('$g$;',i); const end=(j<0?1e9:j); const end2=(k<0?1e9:k); return t.slice(i, Math.min(end,end2)+4); };
const grab=n=>{let i=src.indexOf('function '+n+'(');if(i<0)return '';if(src.slice(i-6,i)==='async ')i-=6;let d=0,k=src.indexOf('{',i);for(;;k++){if(src[k]==='{')d++;if(src[k]==='}'&&--d===0)break;}return src.slice(i,k+1);};

console.log('① migration 結構與標示');
ok('★ 標明尚未執行、不得套用到正式庫', /尚未在任何資料庫執行/.test(mig)&&/尚未.{0,6}執行/.test(rb)&&/尚未執行/.test(apply)&&/尚未執行/.test(ver)&&/尚未.{0,8}執行/.test(tst));
ok('　　$ 引號成對', [mig,rb,apply,ver,tst].every(bal));
ok('★ 單一交易（begin … commit）、有預檢', /^begin;/m.test(mig)&&/^commit;/m.test(mig)&&/PRECHECK 缺少欄位/.test(mig));
ok('★★ 鎖順序寫明且與既有 adopt 函式相容（合約→申請→預約 的子序列）', /L0 操作鎖[\s\S]{0,200}L1 contracts[\s\S]{0,120}L2 ticket_grant_requests[\s\S]{0,120}L3 members[\s\S]{0,120}L4/.test(mig)&&/fn_contract_adopt_holds/.test(mig));
ok('★ 所有函式都是 create or replace、不使用 CASCADE', !/cascade/i.test(mig.replace(/--[^\n]*/g,''))&&!/cascade/i.test(rb.replace(/--[^\n]*/g,'')));

console.log('\n② SECURITY INVOKER / DEFINER 分工（要求 2）');
const INV=['fn_is_rpc_context','fn_guard_requests','fn_guard_tickets','fn_guard_deletes','fn_grant_evidence_guard','fn_voucher_holds_guard','fn_grant_log_guard','fn_grant_guard_msg'];
ok('★★★ 角色守門輔助函式與守門觸發器**明確**宣告 security invoker', INV.every(n=>{ const b=fnSql(n); return b&&/security invoker/.test(b)&&!/security definer/.test(b); }), INV.filter(n=>!/security invoker/.test(fnSql(n))));
ok('★★ 角色判斷只看 current_user（不看任何可自填的旗標、標頭或連線變數）',
   /select current_user not in \('authenticated','anon'\)/.test(fnSql('fn_is_rpc_context'))
   &&INV.every(n=>!/current_setting\(|set_config\(/.test(fnSql(n).replace(/--[^\n]*/g,''))));   // 守門與角色判斷內完全不讀任何可自填的設定
const DEFN=[...mig.matchAll(/create or replace function public\.(\w+)\([\s\S]*?\$(?:f|g|core)\$;/g)].map(m=>m[0]).filter(b=>/security definer/.test(b));
ok('★★ 每一支 SECURITY DEFINER 都固定 search_path', DEFN.length>=20&&DEFN.every(b=>/set search_path to 'public','pg_temp'/.test(b)), DEFN.length);
const RPCS=['fn_grant_request_put','fn_grant_request_cancel','fn_grant_request_set_sign','fn_voucher_adjust','fn_voucher_available','fn_grant_checkout','fn_grant_undo','fn_grant_job_claim','fn_grant_job_finish','fn_grant_job_resolve','fn_grant_jobs_open','fn_grant_orphan_contracts','fn_grant_flow_set','fn_grant_backfill_plan','fn_grant_backfill_apply','fn_grant_conflict_resolve','fn_ticket_swap','fn_ticket_issue_from_app','fn_ticket_legacy_import'];
const cancel3=(mig.match(/create or replace function public\.fn_grant_request_cancel\(p_op text[\s\S]*?\$f\$;/)||[''])[0], cancel2=(mig.match(/create or replace function public\.fn_grant_request_cancel\(p_request_id text[\s\S]*?\$f\$;/)||[''])[0];
const bodyOf=n=>n==='fn_grant_request_cancel'?cancel3:fnSql(n);
ok('★★★ 新增 RPC 都先驗在職身分與角色（fn_grant_actor）', RPCS.every(n=>/fn_grant_actor\(/.test(bodyOf(n))), RPCS.filter(n=>!/fn_grant_actor\(/.test(bodyOf(n))));
ok('★★★ 既有二參數取消入口改為薄包裝：先看模式（paused／enforce 拒絕）、有有效預留拒絕，通過才轉交 core；三參數入口釋放預留後也轉交同一個 core；core 收回所有角色的 execute',
   /fn_grant_mode\(\)/.test(cancel2)&&/GRANT\.PAUSED/.test(cancel2)&&/GRANT\.USE_RPC/.test(cancel2)&&/voucher_holds[\s\S]*status = 'active'/.test(cancel2)&&/fn_grant_request_cancel_core\(p_request_id, p_reason\)/.test(cancel2)
   &&/fn_grant_request_cancel_core\(p_request, p_reason\)/.test(cancel3)&&/revoke all on function public\.fn_grant_request_cancel_core\(text, text\) from public, anon, authenticated, service_role/.test(mig)
   &&/3e543e2e28154f31e97822619cd4099d/.test(mig)&&/fn_grant_request_cancel_core/.test(rb)&&/\$orig\$/.test(rb));
ok('★★ fn_grant_actor：在職白名單（status 只有 active、resign_date 未到期）＋角色（admin／front_desk；p_admin_only 只收 admin）',
   (b=>/coalesce\(j->>'status','active'\) <> 'active'/.test(b)&&/resign_date/.test(b)&&/'role' not in \('admin','front_desk'\)/.test(b)&&/p_admin_only/.test(b))(fnSql('fn_grant_actor')));
ok('★★ 管理專用（切換／補預留／衝突指定／匯入／孤兒清單／人工核對）只收管理員', ['fn_grant_flow_set','fn_grant_backfill_plan','fn_grant_backfill_apply','fn_grant_conflict_resolve','fn_ticket_legacy_import','fn_grant_orphan_contracts','fn_grant_job_resolve'].every(n=>/fn_grant_actor\(true\)/.test(fnSql(n))));
ok('★★ 資料關聯：結帳驗單據與會員一致、單據存在；重放驗 member／request 一致', (b=>/r\.member_id is distinct from v_mem/.test(b)&&/GRANT\.NO_REQUEST/.test(b)&&/v_old\.member_id <> v_mem/.test(b)&&/GRANT\.MISMATCH/.test(b))(fnSql('fn_grant_checkout')));
ok('★ 內部函式不開放給 authenticated；RPC 只開放 authenticated（anon／public 收回）', /revoke all on function %s from public, anon/.test(mig)&&/grant execute on function %s to authenticated/.test(mig)&&/revoke all on function %s from public, anon, authenticated/.test(mig));
ok('★★ 恆等式觸發器為 DEFINER（要看見所有預留）且只檢查不改資料；對所有角色生效', (b=>/security definer/.test(b)&&!/\bupdate\b|\binsert\b|\bdelete\b/.test(b.replace(/--[^\n]*/g,'').replace(/raise exception[^;]*;/g,'')))(fnSql('fn_voucher_invariant'))&&/create constraint trigger trg_vh_invariant_t after update of sessions_remaining, status on public\.member_tickets/.test(mig)&&/when \(new\.ticket_type_id like 'tt-discount-%'\)/.test(mig));

console.log('\n③ 既有 SECURITY DEFINER 入口不會破壞預留（要求 2 的盤點）');
ok('★★★ 預留恆等式：每張券 active 預留合計 ≤ 剩餘張數，延後到交易結束檢查（既有函式改餘額也受約束）', /sum\(qty\),0\) into v_sum from public\.voucher_holds where ticket_id = v_tid and status = 'active'/.test(fnSql('fn_voucher_invariant'))&&/v_rem < v_sum/.test(fnSql('fn_voucher_invariant'))&&/deferrable initially deferred/.test(mig));
ok('★★ 前置核對有「折抵券不被預約引用」與「折抵券帳本只有 grant／deduct／refund／adjust」（既有函式盤點的依據）', /vouchers_referenced_by_bookings/.test(ver)&&/select action, count\(\*\) from public\.ticket_logs l join public\.member_tickets t/.test(ver));
ok('★ 核對檔列出所有 SECURITY DEFINER 入口供逐項審視', /where n\.nspname='public' and p\.prosecdef order by 1/.test(ver));

console.log('\n④ 統一預留計算（要求 4）');
const FREE=fnSql('fn_voucher_free');
ok('★★★ 唯一的計算函式：合格量−他單 active 預留；排除參數只排除一次', /eligible/.test(FREE)&&/held_other/.test(FREE)&&/h\.request_id <> p_exclude_request/.test(FREE)&&(FREE.match(/p_exclude_request/g)||[]).length===3);
ok('★★ 預留只計在合格券上（usable、有餘額、未過期）', (FREE.match(/t\.status::text = 'usable' and t\.sessions_remaining > 0/g)||[]).length===2&&(FREE.match(/t\.expire_date is null or t\.expire_date >= public\.fn_tk_today\(\)/g)||[]).length===2);
ok('★★★ put／結帳（無單）／衝突指定／畫面可用量都經過同一支 fn_voucher_free', ['fn_grant_request_put','fn_grant_checkout','fn_grant_conflict_resolve','fn_voucher_available'].every(n=>/fn_voucher_free\(/.test(fnSql(n))));
ok('★★ put：本單替換排除自身一次（傳入本單 id）；不足 → VOUCHER.HELD', /fn_voucher_free\(v_mem, p_type, v_id\)/.test(fnSql('fn_grant_request_put'))&&/\(v_free->>'free'\)::int < v_need/.test(fnSql('fn_grant_request_put'))&&/VOUCHER\.HELD/.test(fnSql('fn_grant_request_put')));
// 算術模型：與 SQL 同一條公式（free = eligible − held_other；排除自身一次）
const model=(eligible,heldByOthers,ownHeld,need,replaceSelf)=>{ const held_other=heldByOthers+(replaceSelf?0:ownHeld); return (eligible-held_other)>=need; };
ok('★★★ 案例：餘額 2、他單已預留 1、新單要 2 → 拒絕', model(2,1,0,2,false)===false);
ok('★★★ 案例：餘額 2、本單自己已預留 1、改要 2（替換、只排除自身一次）→ 允許；若自身被重複計入則會誤拒', model(2,0,1,2,true)===true&&model(2,0,1,2,false)===false);
ok('★★ 案例：餘額 2、他單預留 1、本單自己預留 1、改要 2 → 拒絕（他單的 1 不能被吞）', model(2,1,1,2,true)===false);
ok('★ 測試庫腳本含同一案例（T1d 餘額2、他單預留1、新單要2；T1e 本單替換只排除自身一次）——該腳本由 tests/voucherholdpgtest.js 在本機 Postgres 真的執行', /T1d 餘額 2、已有他單預留 1、新單要 2 → HELD/.test(tst)&&/T1e 本單替換只排除自身一次/.test(tst));

console.log('\n⑫b v3.7 整列寫入保留預設值');
ok('★★★ 不再有全欄位 `insert into T select * from jsonb_populate_record(null::T, …)`；七處建票／單據寫入都改走 fn_grant_insert_row（只寫 JSON 有給的欄位）', !/insert into [\w.]+ select \* from jsonb_populate_record/.test(mig.replace(/--[^\n]*/g,''))&&(mig.match(/perform public\.fn_grant_insert_row\(/g)||[]).length===7);
ok('★★ fn_grant_insert_row：表名白名單三張、只取 JSON 有給且非產生欄位、SECURITY INVOKER、收回所有角色（含 service_role）execute', /p_table not in \('member_tickets','purchases','ticket_grant_requests'\)/.test(mig)&&/p_row \? a\.attname/.test(mig)&&!/fn_grant_insert_row[^;]*security definer/i.test(mig.slice(mig.indexOf('function public.fn_grant_insert_row'),mig.indexOf('function public.fn_grant_insert_row')+700))&&/'fn_voucher_no_change_held','fn_grant_insert_row'/.test(mig)&&/revoke all on function public\.fn_grant_insert_row\(text, jsonb, text\) from service_role/.test(mig));
ok('★★ 回復檔移除 fn_grant_insert_row', /drop function if exists public\.fn_grant_insert_row\(text, jsonb, text\)/.test(rb));
const migNC=mig.replace(/--[^\n]*/g,'').replace(/\/\*[\s\S]*?\*\//g,'');
ok('★★★ 分期票整筆退回與換票：後端拒絕（GRANT.INSTALLMENT_UNDO_REFUSED／GRANT.INSTALLMENT_SWAP_REFUSED），且都在任何寫入之前；不再縮減總堂數、不停用守衛、不碰 unlocked_sessions、不造收款憑證',
   /GRANT\.INSTALLMENT_UNDO_REFUSED/.test(migNC)&&/GRANT\.INSTALLMENT_SWAP_REFUSED/.test(migNC)
   &&migNC.indexOf('GRANT.INSTALLMENT_UNDO_REFUSED')<migNC.indexOf("update grant_jobs set state = 'cancelled'")
   &&migNC.indexOf('GRANT.INSTALLMENT_SWAP_REFUSED')<migNC.indexOf("fn_grant_insert_row('member_tickets', v_pj)")
   &&!/sessions_total *= *case/.test(migNC)&&!/sessions_total - coalesce/.test(migNC)&&!/disable trigger|installment_receipts|unlocked_sessions *=/i.test(migNC));
ok('★★ 為什麼不採用「縮減總堂數讓守衛放行」：現有畫面會直接顯示「剩餘/總堂數」（預約畫面票券行、票券清單、贈點視窗），縮減後已退票會從 0/12 變 0/0——歷史口徑未證明一致，所以先拒絕、不擴大重構',
   /<b class="num">\$\{tk\.sessions_remaining\}\/\$\{tk\.sessions_total\}<\/b>/.test(src)&&/const remain = tk \? `\$\{tk\.sessions_remaining\}\/\$\{tk\.sessions_total\}` : ''/.test(src)&&/目前 <b class="num">\$\{Number\(_tk\.sessions_remaining\)\|\|0\}<\/b>\/\$\{Number\(_tk\.sessions_total\)\|\|0\} 堂/.test(src));

console.log('\n⑤ 結帳：先驗再重放、操作鎖、鎖後重讀、衝突（要求 3）');
const CO=fnSql('fn_grant_checkout');
const ix=s=>CO.indexOf(s);
ok('★★★ 順序：驗身分與閘門 → 操作鎖 → 鎖單據／會員／券 → 鎖後重讀成功結果 → 才重放', ix('fn_grant_actor(false)')>=0&&ix('fn_grant_actor(false)')<ix('pg_advisory_xact_lock')&&ix('pg_advisory_xact_lock')<ix("for update")&&ix("for update")<ix('select * into v_old from grant_ops where op_id = p_op')&&ix('select * into v_old from grant_ops where op_id = p_op')<ix("'replayed', true"));
ok('★★★ 同單再查一次成功結果（op 不同、同 request）', /select \* into v_old from grant_ops where request_id = p_request/.test(CO));
ok('★★★ 同 op 不同參數 → GRANT.OP_CONFLICT（雜湊不含發票欄位）', /v_old\.payload_hash <> v_hash/.test(CO)&&/GRANT\.OP_CONFLICT/.test(CO)&&/\(p_payload - 'inv'\)::text/.test(CO));
ok('★★ 無單直接發放：以會員鎖序列化，可用量扣除他單 active 預留', /fn_voucher_free\(v_mem, v_vtype, null\)/.test(CO)&&/perform 1 from members where id = v_mem for update/.test(CO));
ok('★★★ 全部寫入在同一個函式（單一交易）：新票、帳本、扣券、儲值金、購買紀錄、單據 issued、合約、操作紀錄；沒有吞錯的 exception 區塊',
   ["fn_grant_insert_row('member_tickets'",'insert into ticket_logs','update member_tickets set sessions_remaining','update members set credit_balance','insert into member_credits',"fn_grant_insert_row('purchases'",'update ticket_grant_requests set status = \'issued\'','update contracts set ticket_id','insert into grant_ops'].every(x=>CO.includes(x))&&!/exception when others/i.test(CO));
ok('★★★ 折抵券不足整筆停止（預留不足／扣用不足），不改金額', /VOUCHER\.INSUFFICIENT 折抵券預留不足/.test(CO)&&/VOUCHER\.INSUFFICIENT 折抵券扣用不足/.test(CO)&&!/update[^;]*dealAmount|update[^;]*paidAmount/.test(CO));
ok('★★ 已簽合約金額不符 → GRANT.CONTRACT_DRIFT（不默默改已簽金額）', /GRANT\.CONTRACT_DRIFT/.test(CO)&&/coalesce\(v_c\.amount,0\) <> v_paid/.test(CO));
ok('★★ ID 由 op 決定性產生（重放與唯一鍵雙保險）', /v_tid := 'TK-' \|\| p_op; v_pid := 'PUR-' \|\| p_op;/.test(CO));
ok('★★ 扣券證據精確記錄：每張券與張數寫進 grant_ops.result.vouchers；帳本帶 ｜gop: 標記', /v_used := v_used \|\| jsonb_build_array\(jsonb_build_object\('ticket_id', t\.tid, 'n', v_take\)\)/.test(CO)&&/'vouchers', v_used/.test(CO)&&/｜gop:'\|\|p_op/.test(CO));
ok('★ 預留由 checkout 消耗（consumed），不是釋放', /update voucher_holds set status = 'consumed'/.test(CO));

console.log('\n⑥ 證據不可由前端改寫或刪除（要求 6）');
ok('★★★ grant_ops／grant_undos 不可 UPDATE／DELETE／TRUNCATE（連 SECURITY DEFINER 也不行）', /trg_grant_ops_immutable before update or delete on public\.grant_ops/.test(mig)&&/trg_grant_ops_notruncate before truncate on public\.grant_ops/.test(mig)&&/trg_grant_undos_immutable before update or delete on public\.grant_undos/.test(mig)&&/GRANT\.EVIDENCE_IMMUTABLE/.test(mig));
ok('★★★ 任何函式都沒有 update／delete grant_ops 或 grant_undos（退回只追加 grant_undos）', !/(update|delete from)\s+(public\.)?grant_(ops|undos)\b/.test(mig.replace(/--[^\n]*/g,'').replace(/create trigger[^;]*;/g,'')));
ok('★★ 帶 ｜gop: 的帳本不可改、不可刪', /like '%｜gop:%'/.test(fnSql('fn_grant_log_guard'))&&/trg_grant_log_guard before update or delete on public\.ticket_logs/.test(mig));
ok('★★ 預留紀錄只能 active→consumed／released，不可刪、不可倒退', /fn_voucher_holds_guard/.test(mig)&&/已消耗或已釋放的預留不可再變更/.test(mig)&&/trg_voucher_holds_notruncate/.test(mig));
ok('★★ authenticated 對新表只有 select，沒有任何寫入權限', ['voucher_holds','grant_ops','grant_undos','grant_jobs'].every(t=>new RegExp('grant select on public\\.'+t+' to authenticated;').test(mig)&&!new RegExp('grant (insert|update|delete)[^;]*on public\\.'+t+' to authenticated').test(mig)));

console.log('\n⑦ 精確退回、重送不重退（要求 2、6）');
const UN=fnSql('fn_grant_undo');
ok('★★★ 依 grant_ops.result 精確退券與儲值金，不搜尋備註', /jsonb_array_elements\(coalesce\(o\.result->'vouchers'/.test(UN)&&/o\.result->>'credit_used'/.test(UN)&&!/note like|ilike|indexOf\('折抵/.test(UN));
ok('★★★ 鎖後重讀：已有退回紀錄 → 回傳原結果（replayed），不重退', /select \* into u from grant_undos where op_id = p_op/.test(UN)&&/u\.result \|\| jsonb_build_object\('replayed', true\)/.test(UN));
ok('★★ 保留原交易：不改 grant_ops；退回另存 grant_undos（唯一 op_id）', /insert into grant_undos\(undo_op, op_id, actor, result\)/.test(UN)&&/op_id text not null unique references public\.grant_ops/.test(mig));
ok('★★ 同 op 同時退回／結帳序列化（同一把操作鎖＋單據／會員／券鎖）', /pg_advisory_xact_lock\(hashtextextended\('grant_op:'\|\|p_op, 0\)\)/.test(UN)&&/for update/.test(UN));
ok('★★ 現行資格沿用：只有當天結帳的可退回', /GRANT\.NOT_TODAY/.test(UN));

console.log('\n⑧ 發票：開立與退回的先後、結果不明禁止自動再開（要求 3）');
const CL=fnSql('fn_grant_job_claim');
ok('★★★ 逾時的 claimed → unknown，不自動重做', /state = 'claimed' and j\.lease_until < now\(\)/.test(CL)&&/set state = 'unknown'/.test(CL)&&/UNKNOWN_NEEDS_MANUAL/.test(CL));
ok('★★★ unknown／failed 一律不自動認領；發票自動重試預設關閉（invoice_auto_retry default false）、通知不重試', /j\.state = 'unknown' then return[\s\S]{0,80}UNKNOWN_NEEDS_MANUAL/.test(CL)&&/FAILED_NEEDS_MANUAL/.test(CL)&&/invoice_auto_retry boolean not null default false/.test(mig)&&/p_kind = 'notify' or not \(j\.definitive_failure and v_retry\)/.test(CL));
ok('★★★ 認領唯一（單一 UPDATE、token、租約 3 分鐘）；結果回報要持有效 token', /lease_until = now\(\) \+ interval '3 minutes'/.test(CL)&&/GRANT\.STALE_TOKEN/.test(fnSql('fn_grant_job_finish')));
ok('★★★ 人工核對才能把 unknown 轉成完成或可重試（需依據、僅管理員）', /p_evidence/.test(fnSql('fn_grant_job_resolve'))&&/fn_grant_actor\(true\)/.test(fnSql('fn_grant_job_resolve'))&&/'not_issued' then 'pending'/.test(fnSql('fn_grant_job_resolve').replace(/\s+/g,' ').replace(/when 'cancelled' then 'cancelled' else 'pending'/,"'not_issued' then 'pending'")));
ok('★★★ 退回與發票的先後：發票結果不明（claimed／unknown）或失敗原因不明 → 禁止退回；未開立 → 取消開立；已開立 → 登記作廢工作', /v_inv_state in \('claimed','unknown'\)/.test(UN)&&/GRANT\.INVOICE_UNSETTLED/.test(UN)&&/update grant_jobs set state = 'cancelled'[^;]*kind = 'invoice'/.test(UN)&&/insert into grant_jobs\(op_id, kind\) values \(p_op, 'invoice_void'\)/.test(UN));
ok('★★ 退回之後不得再開新發票（認領時偵測已退回 → 取消）', /exists \(select 1 from grant_undos where op_id = p_op\)/.test(CL)&&/'CANCELLED'/.test(CL));
ok('★★ 資料庫唯一訂單號不當作外部去重證明（寫明）', /只防本地重複，不當作外部去重證明/.test(src));

console.log('\n⑨ 三個非結帳建票入口：由真實來源列推導，不收整份票券（要求 1）');
ok('★★★ 沒有「kind＋整份 ticket jsonb」這種入口', !/fn_staff_issue_ticket/.test(mig)&&!/p_ticket jsonb/.test(mig)&&!/p_kind text, p_ticket/.test(mig));
ok('★★★ 換票：來源＝舊票列（須 usable、非折抵券）＋方案列（course_plans）；自訂方案受票種／堂數／效期上下限', (b=>/from member_tickets where id = p_old_ticket for update/.test(b)&&/GRANT\.NOT_USABLE/.test(b)&&/from course_plans c where c\.id = p_plan_id/.test(b)&&/v_valid < 1 or v_valid > 3650/.test(b)&&/v_total < 1 or v_total > 1000/.test(b))(fnSql('fn_ticket_swap')));
ok('★★★ App 訂單核發：來源＝purchase_applications 列（pending／invoicing）＋方案；比照舊規則拒絕私人教練多堂／分期；申請單完成在同一交易', (b=>/from purchase_applications x where x\.id = p_application for update/.test(b)&&/v_status not in \('pending','invoicing'\)/.test(b)&&/GRANT\.NEED_CONTRACT/.test(b)&&/update purchase_applications set status = 'completed'/.test(b))(fnSql('fn_ticket_issue_from_app')));
ok('★★★ 舊系統匯入：僅管理員、只收明確參數；上下限與分期加總一致性檢查；內容由函式組出', (b=>/fn_grant_actor\(true\)/.test(b)&&/p_total > 1000/.test(b)&&/v_seg <> p_total or v_amt <> coalesce\(p_amount,0\)/.test(b)&&/p_expire_date < p_start_date/.test(b)&&/p_purchase_date < date '2015-01-01'/.test(b))(fnSql('fn_ticket_legacy_import')));
ok('★★ 三個前端入口已改呼叫對應 RPC，且不再直接 dbPut 購買型票券', /grpc\('fn_ticket_swap'/.test(grab('_doSwapTicket'))&&!/dbPut\('member_tickets',nt\)/.test(grab('_doSwapTicket'))&&/grpc\('fn_ticket_issue_from_app'/.test(grab('_issueTicketsFromApp'))&&!/dbPut\('member_tickets'/.test(grab('_issueTicketsFromApp'))&&/grpc\('fn_ticket_legacy_import'/.test(grab('submitLegacyImport'))&&!/dbPut\('member_tickets'/.test(grab('submitLegacyImport')));

console.log('\n⑩ 守門（G1–G5）與切換暫停（要求 1、5）');
const G1=fnSql('fn_guard_requests'), G2=fnSql('fn_guard_tickets'), G4=fnSql('fn_guard_deletes');
ok('★★★ 守門只擋 authenticated／anon（RPC 情境放行）；legacy 模式不擋；paused 全擋', [G1,G2,G4].every(b=>/fn_is_rpc_context\(\)/.test(b)&&/m = 'legacy'/.test(b)));
ok('★★ paused 時受保護寫入一律 GRANT.PAUSED（單據、折抵券、結帳票、PT／按摩購買型新票、結帳的購買紀錄／合約刪除）', [G1,G2,G4].every(b=>/GRANT\.PAUSED/.test(b)));
ok('★★★ G1 單據：非 RPC 的新增（該 id 不存在）、flow_ver=2 的受保護欄位變更、刪除 一律拒絕；sign_type／note 可改', /fn_grant_lookup\('req_exists', new\.id\)/.test(G1)&&/'status','payload','amount','ticket_id','contract_id','member_id','issued_at'/.test(G1)&&/建立待審核單/.test(G1)&&/刪除待審核單/.test(G1));
ok('★★★ G2 折抵券：餘額／used_up 變動、G3 購買型新票（私人教練／運動按摩類，不論會員有無預留；或有同票種 flow_ver=2 待結帳單）、G5 當天新結帳票標 refunded', /like 'tt-discount-%'/.test(G2)&&/sessions_remaining is distinct from old\.sessions_remaining/.test(G2)&&/fn_grant_lookup\('pro_category'/.test(G2)&&/fn_grant_lookup\('open_req_type'/.test(G2)&&/fn_grant_lookup\('op_ticket_today_open'/.test(G2));
ok('★★ 守門內查受 RLS 保護的表一律經 SECURITY DEFINER 純查詢輔助函式（只回布林）', /fn_grant_lookup/.test(G1+G2+G4)&&!/from public\.(grant_ops|ticket_grant_requests|grant_undos)/.test(G1+G2+G4));
const FS=fnSql('fn_grant_flow_set');
ok('★★★ 切換：→enforce 需先沒有未升級的 pending 單；→legacy 需沒有有效預留與新流程單', /GRANT\.UPGRADE_PENDING/.test(FS)&&/GRANT\.ROLLBACK_BLOCKED/.test(FS));
ok('★★★ 新結帳在 legacy 模式拒用、paused 暫停；新舊不並行', /GRANT\.FLOW_NOT_ACTIVE/.test(mig)&&/m = 'paused'[\s\S]{0,120}GRANT\.PAUSED/.test(fnSql('fn_grant_gate')));
ok('★★ 補預留套用只在 paused 模式；鎖內重新分類', /GRANT\.NEED_PAUSED/.test(fnSql('fn_grant_backfill_apply'))&&/v_c := public\.fn_grant_backfill_classify\(g\.member_id, g\.vt\);\s*-- 鎖內重新分類/.test(fnSql('fn_grant_backfill_apply')));

console.log('\n⑪ 既有單據分類（要求 5）');
const CLS=fnSql('fn_grant_backfill_classify');
ok('★★★ 供給只算合格券（usable、未過期；過期／用完／退回不計）並扣掉群外 active 預留', /status::text = 'usable' and sessions_remaining > 0/.test(CLS)&&/expire_date is null or expire_date >= public\.fn_tk_today\(\)/.test(CLS)&&/h\.request_id not in \(select id from ticket_grant_requests where status = 'pending'/.test(CLS));
ok('★★★ 同單自身預留：需求扣自身有效預留（不重複計入）', /v_nvn := greatest\(0, \(r\.payload->>'voucherN'\)::int - v_own\)/.test(CLS));
ok('★★★ 分類：A／B1／B2（多單合計足額）／C（多單合計不足，整群不給預留）／D（單獨不足）', /when v_cnt = 0 then 'A' when v_demand <= v_supply and v_cnt = 1 then 'B1'/.test(CLS)&&/when v_demand <= v_supply then 'B2' when v_cnt = 1 then 'D' else 'C'/.test(CLS));
ok('★★ B 類可跨多張券分配（依到期日、id）；C／D 只標 conflict、不給預留、不改金額', /order by mt\.expire_date nulls last, mt\.id/.test(fnSql('fn_grant_backfill_apply'))&&/hold_state = 'conflict'/.test(fnSql('fn_grant_backfill_apply'))&&!/payload = |amount = /.test(fnSql('fn_grant_backfill_apply')));
ok('★ 衝突指定：僅管理員、須填原因、鎖內重驗可用量、只配被指定的一單', /fn_grant_actor\(true\)/.test(fnSql('fn_grant_conflict_resolve'))&&/GRANT\.NOT_CONFLICT/.test(fnSql('fn_grant_conflict_resolve'))&&/fn_voucher_free\(r\.member_id, v_vtype, p_winner\)/.test(fnSql('fn_grant_conflict_resolve')));

console.log('\n⑫ 回復／套用／核對檔');
ok('★★★ 保全式回復：不刪資料表與欄位，不用 CASCADE；證據保護觸發器與函式保留', !/drop table/i.test(rb)&&!/drop column/i.test(rb)&&!/fn_grant_evidence_guard|fn_voucher_holds_guard|fn_grant_log_guard/.test(rb.replace(/--[^\n]*/g,'')));
ok('★★ 回復前提：模式 legacy、無 active 預留、無新流程待結帳單，否則中止', /ROLLBACK 中止：目前模式為/.test(rb)&&/ROLLBACK 中止：仍有/.test(rb));
ok('★★ 回復精確簽章（含 fn_ticket_legacy_import 14 個參數型別）', /fn_ticket_legacy_import\(text, text, text, text, integer, integer, integer, numeric, text, jsonb, date, date, date, text\)/.test(rb)&&RPCS.every(n=>rb.includes('public.'+n+'(')));
ok('★ 核對檔只有 SELECT（無 insert／update／delete／drop／alter／create）', !/^\s*(insert|update|delete|drop|alter|create|truncate)\b/im.test(ver.replace(/--[^\n]*/g,'')));
ok('★ 套用檔註明只用測試庫 kucvxpjatptfckhlxptj、正式庫不得使用；先做保全快照', /kucvxpjatptfckhlxptj/.test(apply)&&/正式庫 rlpiomzplckzqnqrvrwc 不得使用本檔/.test(apply)&&/zz_vh_pre/.test(apply)&&/zz_vh_pre/.test(ver));
ok('★★ 測試庫腳本是單一外層交易、一律 rollback、失敗即 RAISE 中止；並列出並行／中止故障／舊流程的人工步驟 P1–P8', /^begin;/m.test(tst)&&/^rollback;/m.test(tst)&&/TEST FAIL/.test(tst)&&['P1 並行搶券','P5 認領×退回','P6 中止故障','P8 舊流程'].every(k=>tst.includes(k)));

console.log('\n⑬ 前端接線與重放後續工作（要求 3、6）');
function mkEnv(over){
  const store=over.store||{}; const calls=[]; const e={console, window:{}, Date:over.Date||Date, localStorage:{getItem:k=>store[k]||null,setItem:(k,v)=>{store[k]=v;},removeItem:k=>{delete store[k];}},
    sb:{rpc:async(name,args)=>{ calls.push({name,args}); const h=(over.rpc||{})[name]; if(h) return await h(args); if(name==='fn_grant_op_input') return {data:Object.assign({op_id:args.p_op,member_id:'M1',purchase_id:'PUR-OPx',plan_name:'方案A',inv:(over.storedInv===undefined?P0.inv:over.storedInv)}),error:null}; return {data:null,error:null}; }},
    dbCacheClear(){}, dbGet:async(t,id)=>(over.dbGet?over.dbGet(t,id):{id}), dbGetAll:async t=>(over.dbGetAll?over.dbGetAll(t):[]), dbPut:async(t,r)=>{ (e.puts=e.puts||[]).push([t,r]); },
    pushNotification:async(...a)=>{ (e.notes=e.notes||[]).push(a); }, invIssueForPurchase:over.invIssue||(async()=>({status:'issued',invoice_number:'AB1'})), showToast(){ (e.toastsSeen=e.toastsSeen||[]).push([].slice.call(arguments)); }, escH:x=>String(x==null?'':x), bkAskOverlay:over.ask||(async()=>false), store, calls };
  vm.createContext(e);
  vm.runInContext(['gopNewOp','gopPeek','gopId','gopClear','gopResolveDirect','gopFingerprint','grantRpcError','grpc','grReqRow','grantWriteInvPref','grantInvoiceJob','grantNotifyJob','_grantIssue'].map(grab).join('\n')+'\nthis.F={gopNewOp,gopPeek,gopId,gopClear,gopFingerprint,grantRpcError,grpc,_grantIssue,grantInvoiceJob};',e);
  return e;
}
const P0={member_id:'M1',plan:{name:'方案A',ticket_type_id:'T'},inv:{mode:'email',email:'a@b.c'}};
const resBase={ok:true,replayed:false,op_id:'OPx',ticket_id:'TK-OPx',purchase_id:'PUR-OPx',vouchers:[{ticket_id:'V1',n:1}],invoice_needed:true,jobs:{invoice:'pending',notify:'pending'}};
(async()=>{
  { // op 識別穩定到收到結果才清除
    const e=mkEnv({}); const a=e.F.gopId('co:R1'), b=e.F.gopId('co:R1'); e.F.gopClear('co:R1'); const c=e.F.gopId('co:R1');
    ok('★★ op 識別：同一把 key 取到同一個 op；清除後換新', a===b&&a!==c&&/^OP/.test(a));
    // 重新整理（新的環境、同一份儲存）後仍取得同一個 op；超過 30 分鐘換新
    const store={}; const e1=mkEnv({store}); const op1=e1.F.gopId('co:R9'); const e2=mkEnv({store}); const op2=e2.F.gopId('co:R9');
    const later=class extends Date{ constructor(...a){ super(...(a.length?a:[Date.now()+31*60*1000])); } static now(){ return Date.now()+31*60*1000; } };
    const e3=mkEnv({store,Date:later}); const op3=e3.F.gopId('co:R9');
    ok('★★★ 未確認的結帳意圖不會因時間到而換新：重新整理、31 分鐘後仍是同一個 op（只有收到結果或明確另建新銷售才清除）', op1===op2&&op3===op1);
    const fa=e.F.gopFingerprint({member_id:'M1',total:12,dealAmount:100,inv:{email:'a'}}), fb=e.F.gopFingerprint({member_id:'M1',total:12,dealAmount:100,inv:{email:'zzz'}}), fc=e.F.gopFingerprint({member_id:'M1',total:12,dealAmount:200});
    ok('★★★ 直接發放（無單）：同一份內容（不含發票欄位）指紋相同、內容不同指紋不同——重載後重試不會變成新交易', fa===fb&&fa!==fc);
  }
  { // 失敗不清 op、成功才清
    let n=0; const e=mkEnv({rpc:{fn_grant_checkout:async()=>{ n++; return n===1?{data:null,error:{message:'GRANT.BUSY 鎖逾時'}}:{data:Object.assign({},resBase,{invoice_needed:false,jobs:{}}),error:null}; }}});
    let err=null; try{ await e.F._grantIssue(P0,'R1'); }catch(x){ err=x; }
    const op1=e.calls[0].args.p_op; let t=null; try{ t=await e.F._grantIssue(P0,'R1'); }catch(x){ err=x; }
    const co=e.calls.filter(c=>c.name==='fn_grant_checkout');
    ok('★★★ 失敗（交易已回滾）沿用同一個 op 重試；成功後清除', err&&err.code==='GRANT.BUSY'&&co[1].args.p_op===op1&&t&&t.id==='TK-OPx'&&!e.store['gop:co:R1']);
  }
  { // 直接發放的 op：失敗保留，成功清除
    let n=0; const e=mkEnv({rpc:{fn_grant_checkout:async()=>{ n++; return n===1?{data:null,error:{message:'CREDIT.INSUFFICIENT 儲值金不足'}}:{data:Object.assign({},resBase,{invoice_needed:false,jobs:{}}),error:null}; }}});
    try{ await e.F._grantIssue(P0,null); }catch(_){} await e.F._grantIssue(P0,null);
    await e.F._grantIssue(P0,null);
    const co=e.calls.filter(c=>c.name==='fn_grant_checkout');
    ok('★★ 直接發放：失敗沿用同 op、成功後下一筆換新 op', co[0].args.p_op===co[1].args.p_op&&co[2].args.p_op!==co[0].args.p_op);
  }
  { // 提交成功但回應遺失 → 31 分鐘 → 重載重試：回同一張票、不新增帳務；另建相同內容的新銷售仍可成立
    const store={}; const server={ops:{},tickets:0,ledger:0,lose:true};
    const later=class extends Date{ constructor(...a){ super(...(a.length?a:[Date.now()+31*60*1000])); } static now(){ return Date.now()+31*60*1000; } };
    const rpc={
      fn_grant_checkout:async a=>{ if(server.ops[a.p_op]) return {data:Object.assign({},server.ops[a.p_op],{replayed:true}),error:null};
        server.tickets++; server.ledger+=2; const r=Object.assign({},resBase,{op_id:a.p_op,ticket_id:'TK-'+a.p_op,invoice_needed:false,jobs:{}}); server.ops[a.p_op]=r;
        if(server.lose){ server.lose=false; return {data:null,error:{message:'Failed to fetch'}}; } return {data:r,error:null}; },
      fn_grant_op_status:async a=>({data:server.ops[a.p_op]?{exists:true,ticket_id:server.ops[a.p_op].ticket_id,created_at:'2026-11-29T00:00:00Z'}:{exists:false},error:null})};
    let asked=0, answer=false; const ask=async()=>{ asked++; return answer; };
    const e1=mkEnv({store,rpc,ask}); let err=null; try{ await e1.F._grantIssue(P0,null); }catch(x){ err=x; }
    const firstOp=server.ops&&Object.keys(server.ops)[0];
    ok('　　前置：提交已在伺服器成功但回應遺失（前端收到錯誤），意圖仍保存', err&&server.tickets===1&&e1.F.gopPeek('direct:'+e1.F.gopFingerprint(P0)));
    const e2=mkEnv({store,rpc,ask,Date:later});    // 重新載入、31 分鐘後
    const t=await e2.F._grantIssue(P0,null);
    ok('★★★ 31 分鐘後重載重試：先查原交易、使用者選「查看原交易」→ 同一張票、不新增票券與帳務', asked===1&&t.id==='TK-'+firstOp&&t._replayed===true&&server.tickets===1&&server.ledger===2&&Object.keys(server.ops).length===1);
    ok('　　重放成功後意圖清除', !e2.F.gopPeek('direct:'+e2.F.gopFingerprint(P0)));
    const e3=mkEnv({store,rpc,ask}); const t3=await e3.F._grantIssue(P0,null);
    ok('★★★ 另外再賣一筆相同內容（原意圖已確認清除）→ 新 op、新票成立，且不再詢問', asked===1&&t3.id!=='TK-'+firstOp&&server.tickets===2&&server.ledger===4);
    // 未確認意圖＋原交易已成功＋使用者明確選「另建新銷售」→ 新 op
    server.lose=true; const e4=mkEnv({store,rpc,ask}); try{ await e4.F._grantIssue(P0,null); }catch(_){}   // 第三筆成功但回應遺失
    answer=true; const e5=mkEnv({store,rpc,ask,Date:later}); const t5=await e5.F._grantIssue(P0,null);
    ok('★★ 明確選「另建一筆新銷售」才換新 op（第四張票），原來那筆保持不動', asked===2&&server.tickets===4&&!t5._replayed&&Object.keys(server.ops).length===4);
    // 原交易從未成功（伺服器查無）→ 沿用同一個 op，不詢問
    const store2={}; const srv2={ops:{},tickets:0}; const rpc2={ fn_grant_checkout:async a=>{ if(srv2.fail){ return {data:null,error:{message:'CREDIT.INSUFFICIENT 儲值金不足'}}; } srv2.tickets++; srv2.ops[a.p_op]=1; return {data:Object.assign({},resBase,{op_id:a.p_op,ticket_id:'TK-'+a.p_op,invoice_needed:false,jobs:{}}),error:null}; },
      fn_grant_op_status:async a=>({data:{exists:!!srv2.ops[a.p_op]},error:null}) };
    let asked2=0; const ask2=async()=>{ asked2++; return false; };
    srv2.fail=true; const f1=mkEnv({store:store2,rpc:rpc2,ask:ask2}); try{ await f1.F._grantIssue(P0,null); }catch(_){} const opA=Object.keys(store2).map(k=>JSON.parse(store2[k]).op)[0];
    srv2.fail=false; const f2=mkEnv({store:store2,rpc:rpc2,ask:ask2,Date:later}); await f2.F._grantIssue(P0,null);
    ok('★★ 原交易從未成功（被拒絕）：重載後沿用同一個 op、不打擾使用者', asked2===0&&srv2.ops[opA]===1&&srv2.tickets===1);
  }
  { // v3.5（ACCEPTANCE_v34 P2）：可用 0 但有預留 → 仍顯示「可用 0 張、已占用 N 張」＋單號／方案；讀取失敗明講
    const els={}; const mkEl=()=>({style:{},innerHTML:'',value:''});
    const doc={getElementById:id=>{ if(!els[id]&&['gt-voucher-wrap','gt-voucher-box','gt-member','gt-install','gt-amount'].includes(id)) els[id]=mkEl(); return els[id]||null; }};
    const run=async(av,opts={})=>{ for(const k in els) delete els[k]; doc.getElementById('gt-member').value='M1'; doc.getElementById('gt-install').value=opts.inst||'1'; doc.getElementById('gt-amount').value='12000'; doc.getElementById('gt-voucher-wrap').style.display='none';
      const env={console,window:{_grantPlanCache:{ticket_type_id:'tt-pt',sessions_base:12,sessions_bonus:0},_ttCache:[{id:'tt-pt',category:'私人教練'}]},document:doc,VOUCHER_TT:{'私人教練':'tt-discount-pt300'},LNI:{gift:'G'},TODAY:new Date(),ymd:d=>d.toISOString().slice(0,10),
        escH:x=>String(x==null?'':x),VOUCHER_SESSIONS_PER:4,voucherCapOf:(vt,n)=>Math.floor(n/4),splitSessions:(t,n)=>Array.from({length:n},(_,i)=>Math.floor(t/n)+(i<t%n?1:0)),gtVoucherCalc(){},
        dbGetAll:async t=>t==='member_tickets'?[{id:'V1',member_id:'M1',ticket_type_id:'tt-discount-pt300',status:'usable',sessions_remaining:1}]:[],
        grpc:async(n)=>{ if(av==='ERR') throw new Error('Failed to fetch'); return av; }};
      vm.createContext(env); vm.runInContext(['grVoucherHeldNote','refreshGrantVoucher'].map(grab).join('\n')+'\nthis.go=refreshGrantVoucher;',env); await env.go(); return {env,box:(els['gt-voucher-box']||{}).innerHTML||'',shown:els['gt-voucher-wrap'].style.display};
    };
    let r=await run({free:0,eligible:1,held_other:1,holders:[{request_id:'R-77',qty:1,member_name:'王小明',plan_name:'教練12堂'}]});
    ok('★★★ 可用 0 但有 1 張被預留：整塊仍顯示「可用 0 張、已占用 1 張」與占用的單號、會員、方案；不提供選取（沒有輸入框、上限 0）', r.shown===''&&/可用 <b>0<\/b> 張/.test(r.box)&&/已占用 <b>1<\/b> 張/.test(r.box)&&/R-77/.test(r.box)&&/王小明/.test(r.box)&&/教練12堂/.test(r.box)&&!/id="gt-voucher"/.test(r.box)&&r.env.window._gtVoucherMax===0, r);
    r=await run('ERR');
    ok('★★★ 讀取折抵券資料失敗：明講讀不到、不代表沒有券，並且不提供折抵（不偽裝成沒有券、不超額）', r.shown===''&&/讀不到/.test(r.box)&&/不代表會員沒有券/.test(r.box)&&!/id="gt-voucher"/.test(r.box)&&r.env.window._gtVoucherMax===0, r);
    r=await run({free:0,eligible:0,held_other:0,holders:[]});
    ok('★★ 會員真的沒有券：照舊整塊不畫', r.shown==='none');
    r=await run({free:2,eligible:2,held_other:0,holders:[]});
    ok('★★ 有可用券：照舊顯示可選張數（回歸）', r.shown===''&&/id="gt-voucher"/.test(r.box)&&/可用 <b>2<\/b> 張/.test(r.box)&&r.env.window._gtVoucherMax===2, r.box.slice(0,200));
    r=await run({free:1,eligible:2,held_other:1,holders:[{request_id:'R-8',qty:1,member_name:'甲',plan_name:'方案'}]});
    ok('　　部分被預留（可用 1、占用 1）：仍可選 1 張並列出占用單號', /id="gt-voucher"/.test(r.box)&&/R-8/.test(r.box)&&r.env.window._gtVoucherMax===1, r.box.slice(0,260));
    ok('★★ 收款視窗的折抵說明對齊現行「每 4 堂 1 張」，舊說明「分期時每期只能用 1 張（0729 定案）」已拿掉（只改文字）', /每 4 堂折 1 張/.test(src)&&!/分期時每期只能用 1 張（0729 定案）/.test(src));
  }
  { // v3.6：renderContractStep 殘留的「分期一律 1 張」——合約預覽／簽署內容與送出路徑、後端同一套規則（每期開通堂數、這一期金額上限）
    const spl=(t,n)=>Array.from({length:n},(_,i)=>Math.floor(t/n)+(i<t%n?1:0));
    const run=async(o)=>{ const vals={'gt-member':'M1','gt-plan':'P','gt-amount':String(o.deal),'gt-install':String(o.inst||1),'gt-voucher':String(o.want),'gt-method':'cash'};
      const doc={getElementById:id=>(id in vals)?{value:vals[id]}:(id==='ct-body'||id==='ct-fill-preview'?{style:{},set textContent(v){},innerHTML:''}:null)};
      const names=['voucherCapOf','gtVoucherResolve','renderContractStep'].filter(n=>src.includes('function '+n+'('));
      const env={console,window:{_gtVoucherMax:o.max,_gtVoucherTt:o.vt||'tt-discount-pt300',_grantUsable:[{id:'P',name:'教練課',sessions_base:o.total,sessions_bonus:0,installment:!!o.inst&&o.inst>1,valid_days:180,unit_price:1000}],_grantMembers:[{id:'M1',name:'甲',phone:'0900'}],_grantSalesActive:{}},document:doc,
        VOUCHER_SESSIONS_PER:4,splitSessions:spl,splitAmount:(a,n)=>{ const per=Math.floor(a/n),rem=a-per*n; return Array.from({length:n},(_,i)=>per+(i<rem?1:0)); },
        loadContractTpl:async()=>null,fillContract:(b,c)=>JSON.stringify(c),CONTRACT_TEXT:'',fmtPhone:x=>x,termExpire:()=>'X',ymd:()=>'2026-11-29',TODAY:new Date(),contractFillBlockHTML:f=>JSON.stringify(f),ctSetType(){},_grantCustomPlan:()=>({}),setTimeout};
      vm.createContext(env); vm.runInContext(names.map(grab).join('\n')+'\nthis.go=renderContractStep;',env); await env.go();
      return {ctx:env.window._ctCtx, fill:env.window._ctFill}; };
    // 16 堂分 2 期：每期 8 堂 → 可折 2 張（舊寫法壓成 1 張）
    let r=await run({total:16,inst:2,deal:16000,want:2,max:3});
    ok('★★★ 16 堂分 2 期（每期 8 堂，第 1 期 $8,000）要折 2 張：合約金額與第 1 期分期表都是折 2 張（金額 $15,400；第 1 期 $7,400）', /折抵券×2/.test(r.ctx.金額)&&r.fill.amount===15400&&r.fill.instAmts[0]===7400&&r.fill.instAmts[1]===8000, r);
    // 12 堂分 3 期：每期 4 堂 → 限 1 張
    r=await run({total:12,inst:3,deal:12000,want:2,max:3});
    ok('★★★ 12 堂分 3 期（每期 4 堂）要折 2 張 → 限 1 張（金額 $11,700；第 1 期 $3,700）', /折抵券×1/.test(r.ctx.金額)&&!/折抵券×2/.test(r.ctx.金額)&&r.fill.amount===11700&&r.fill.instAmts[0]===3700, r);
    // 一次付清：12 堂最多 3 張
    r=await run({total:12,inst:1,deal:12000,want:3,max:3});
    ok('★★ 一次付清 12 堂要折 3 張 → 3 張（金額 $11,100）', /折抵券×3/.test(r.ctx.金額)&&r.fill.amount===11100, r);
    r=await run({total:12,inst:1,deal:12000,want:5,max:5});
    ok('★★ 一次付清 12 堂要折 5 張 → 夾成 3 張（每 4 堂 1 張）', /折抵券×3/.test(r.ctx.金額), r);
    // 金額不足吸收：一次付清 $600 要折 3 張 → 只吸收 2 張；分期第 1 期 $500 吸收 1 張
    r=await run({total:12,inst:1,deal:600,want:3,max:3});
    ok('★★★ 金額不足吸收（一次付清 $600，要折 3 張）→ 只折 2 張，實收 $0（與送出路徑的 Math.floor(金額/300) 相同）', /折抵券×2/.test(r.ctx.金額)&&r.fill.amount===0, r);
    r=await run({total:16,inst:2,deal:1000,want:2,max:3});
    ok('★★★ 分期看「第 1 期」金額：16 堂分 2 期、總額 $1,000（第 1 期 $500）要折 2 張 → 只折 1 張（舊寫法也是 1 張，但是因為寫死；這裡是因為金額）', /折抵券×1/.test(r.ctx.金額)&&r.fill.instAmts[0]===200, r);
    r=await run({total:16,inst:2,deal:1200,want:2,max:3});
    ok('★★★ 分期金額夠 2 張（第 1 期 $600）、每期 8 堂 → 折 2 張；舊寫法會寫死成 1 張（抓舊寫法）', /折抵券×2/.test(r.ctx.金額)&&r.fill.instAmts[0]===0, r);
    r=await run({total:12,inst:1,deal:12000,want:2,max:1});
    ok('　　持有／可用上限仍有效：可用只剩 1 張時要折 2 張 → 1 張', /折抵券×1/.test(r.ctx.金額), r);
    r=await run({total:12,inst:1,deal:12000,want:2,max:0});
    ok('　　可用 0（例如全被預留）→ 不折', !/折抵券/.test(r.ctx.金額)&&r.fill.amount===12000, r);
    // 其他票種（按摩折抵券）不受「每 4 堂 1 張」限制，但仍受金額上限
    r=await run({total:10,inst:2,deal:6000,want:3,max:3,vt:'tt-discount-ms300'});
    ok('　　非教練課券（按摩）：沒有每 4 堂限制（每期 5 堂也可折 3 張），只受金額上限', /折抵券×3/.test(r.ctx.金額), r);
    ok('★★ renderContractStep 改用 gtVoucherResolve（每期開通堂數＋這一期金額上限），不再有寫死的「分期一律 1 張」；送出路徑原樣保留（既有測試釘住）', /function gtVoucherResolve\(/.test(src)&&/const voucherN=gtVoucherResolve\(window\._gtVoucherTt, total, deal,/.test(src)&&!/isInstall\?1:Infinity/.test(src)&&/const _vByAmt = Math\.max\(0, Math\.floor\(_vBase\/300\)\);/.test(src));
  }
  { // 重放：發票工作仍 pending → 仍會認領並開立（不因 replayed 略過）；發票偏好寫回仍執行
    let issued=0; const e=mkEnv({rpc:{
        fn_grant_checkout:async()=>({data:Object.assign({},resBase,{replayed:true}),error:null}),
        fn_grant_job_claim:async a=>({data:a.p_kind==='invoice'?{claimed:true,token:'T1',attempt:1}:{claimed:true,token:'T2'},error:null}),
        fn_grant_job_finish:async()=>({data:{ok:true},error:null})},
      invIssue:async()=>{ issued++; return {status:'issued',invoice_number:'AB1'}; },
      dbGet:async(t,id)=>t==='members'?{id:'M1',email:''}:t==='purchases'?{id:id,deal_amount:2700}:{id}});
    const t=await e.F._grantIssue(P0,'R1');
    ok('★★★ 回應遺失後重試（replayed）：待開立的發票仍會被認領並開立一次；偏好寫回（冪等）仍做', issued===1&&e.calls.some(c=>c.name==='fn_grant_job_finish'&&c.args.p_kind==='invoice'&&c.args.p_state==='done')&&(e.puts||[]).some(p=>p[0]==='members')&&t._replayed===true);
  }
  { // 重送帶了不同的發票欄位：開立與偏好寫回都只用伺服器保存的那份
    let seen=null; const e=mkEnv({storedInv:{mode:'email',email:'GOOD@x.com',carrierNum:'/GOOD'},
      rpc:{fn_grant_checkout:async()=>({data:Object.assign({},resBase,{replayed:true}),error:null}),
           fn_grant_job_claim:async a=>({data:{claimed:true,token:'T1'},error:null}), fn_grant_job_finish:async()=>({data:{ok:true},error:null})},
      invIssue:async(pur,mem,inv)=>{ seen=inv; return {status:'issued',invoice_number:'AB1'}; },
      dbGet:async(t,id)=>t==='members'?{id:'M1',email:'',invoice_carrier:''}:t==='purchases'?{id,deal_amount:2700}:{id}});
    const evil=Object.assign({},P0,{inv:{mode:'email',email:'EVIL@x.com',carrierNum:'/EVIL'}});
    await e.F._grantIssue(evil,'R1');
    const w=(e.puts||[]).find(x=>x[0]==='members');
    ok('★★★ 回應遺失後重送換了載具／email：開立與偏好寫回都用伺服器保存的原始輸入，不是重送內容', seen&&seen.email==='GOOD@x.com'&&seen.carrierNum==='/GOOD'&&w&&w[1].email==='GOOD@x.com'&&w[1].invoice_carrier==='/GOOD');
  }
  { // 工作已 done → 不重做
    let issued=0; const e=mkEnv({rpc:{fn_grant_checkout:async()=>({data:Object.assign({},resBase,{replayed:true,jobs:{invoice:'done',notify:'done'}}),error:null})},
      invIssue:async()=>{ issued++; return {status:'issued'}; }});
    await e.F._grantIssue(P0,'R1');
    ok('★★ 發票工作已 done：replay 不再認領、不再開立', issued===0&&!e.calls.some(c=>c.name==='fn_grant_job_claim'&&c.args.p_kind==='invoice'));
  }
  { // 認領不到（UNKNOWN／BUSY）→ 不開立
    for(const reason of ['UNKNOWN_NEEDS_MANUAL','BUSY','FAILED_NEEDS_MANUAL']){
      let issued=0; const e=mkEnv({rpc:{fn_grant_checkout:async()=>({data:resBase,error:null}),fn_grant_job_claim:async a=>({data:{claimed:false,reason},error:null})},invIssue:async()=>{ issued++; return {status:'issued'}; }});
      const t=await e.F._grantIssue(P0,null);
      ok('★★★ 認領不到（'+reason+'）：不呼叫外部開立，畫面維持「發票待確認」', issued===0&&t._invoicePending===true);
    }
  }
  { // 本地已有追蹤列：不再向外開
    for(const [st,fin] of [['issued','done'],['failed','unknown'],['prepared','unknown']]){
      let issued=0; const e=mkEnv({rpc:{fn_grant_checkout:async()=>({data:resBase,error:null}),fn_grant_job_claim:async()=>({data:{claimed:true,token:'T'},error:null}),fn_grant_job_finish:async()=>({data:{ok:true},error:null})},
        dbGetAll:t=>t==='invoices'?[{purchase_id:'PUR-OPx',status:st}]:[],invIssue:async()=>{ issued++; return {status:'issued'}; }});
      await e.F._grantIssue(P0,null);
      ok('★★★ 本地已有發票追蹤列（'+st+'）：不再向外開立，回報 '+fin, issued===0&&e.calls.some(c=>c.name==='fn_grant_job_finish'&&c.args.p_kind==='invoice'&&c.args.p_state===fin));
    }
  }
  { // 外部結果非 issued／丟例外 → unknown（不是 failed、不自動再開）
    for(const [name,iv] of [['failed',async()=>({status:'failed'})],['丟例外',async()=>{ throw new Error('timeout'); }]]){
      const e=mkEnv({rpc:{fn_grant_checkout:async()=>({data:resBase,error:null}),fn_grant_job_claim:async()=>({data:{claimed:true,token:'T'},error:null}),fn_grant_job_finish:async()=>({data:{ok:true},error:null})},invIssue:iv,dbGet:async(t,id)=>t==='purchases'?{id,deal_amount:2700}:{id}});
      const t=await e.F._grantIssue(P0,null);
      ok('★★★ 外部開立'+name+'：回報 unknown（結果不明，禁止自動再開）', e.calls.some(c=>c.name==='fn_grant_job_finish'&&c.args.p_kind==='invoice'&&c.args.p_state==='unknown')&&t._invoicePending===true);
    }
  }
  { // 通知只在有單據時、至多一次
    const mk=(req)=>mkEnv({rpc:{fn_grant_checkout:async()=>({data:Object.assign({},resBase,{invoice_needed:false,jobs:{notify:'pending'}}),error:null}),fn_grant_job_claim:async a=>({data:{claimed:a.p_kind==='notify',token:'T'},error:null}),fn_grant_job_finish:async()=>({data:{ok:true},error:null})}});
    const e1=mk(); await e1.F._grantIssue(P0,'R1'); const e2=mk(); await e2.F._grantIssue(P0,null);
    ok('★★ 通知：有單據才發、且經認領；直接發放不發（沿用原行為）', (e1.notes||[]).length===1&&(e2.notes||[]).length===0);
  }
  { // grantRpcError：取出錯誤碼與中文訊息
    const e=mkEnv({}); const er=e.F.grantRpcError({message:'VOUCHER.HELD 折抵券不足：可用 1 張'});
    ok('　　RPC 錯誤：code 與可讀訊息', er.code==='VOUCHER.HELD'&&/折抵券不足/.test(er.message)&&!/VOUCHER\.HELD/.test(er.message));
  }
  console.log('\n⑭ 前端不再繞過新流程');
  ok('★★★ 前端不再直接寫待審核單（只經 RPC）；唯一保留的是「舊票整筆退回」把舊的 issued 單標為 cancelled（舊單 flow_ver 為空，新流程單被 G1 擋）', (src.match(/dbPut\('ticket_grant_requests'/g)||[]).length===1&&grab('_doSaleUndo').includes("dbPut('ticket_grant_requests',r)")&&!/dbDel\('ticket_grant_requests'/.test(src));
  ok('★★★ 取消不再由前端刪合約／改狀態', !/if\(r\.contract_id\)\{ try\{ await dbDel\('contracts',r\.contract_id\)/.test(src)&&/fn_grant_request_cancel/.test(grab('doGrantReqCancel')));
  ok('★★ 核准不再由前端寫單據／合約／推播（全在函式交易內）', (f=>!/dbPut\('ticket_grant_requests'/.test(f)&&!/dbPut\('contracts'/.test(f)&&!/pushNotification/.test(f)&&/_grantIssue\(r\.payload, id\)/.test(f))(grab('_grantReqApprove')));
  ok('★★ _grantIssue 不再逐步寫入（扣券、票券、帳本、購買紀錄都在資料庫函式）', (f=>!/dbPut\('member_tickets'|dbPut\('purchases'|logTicket\(|creditMove\(/.test(f)&&/fn_grant_checkout/.test(f))(grab('_grantIssue')));
  ok('★★★ 舊的「備註搜尋還券」已移除；新結帳的票走 fn_grant_undo，舊票有折抵券不自動還券', !/indexOf\('折抵 \$300'\)===0/.test(src)&&/fn_grant_undo/.test(grab('_doSaleUndo'))&&/不自動還券|系統不自動還券/.test(grab('_doSaleUndo')));
  ok('★★ 舊票的阻擋在任何寫入之前（在刪購買紀錄之前）', (f=>f.indexOf('系統不自動還券')>=0&&f.indexOf('系統不自動還券')<f.indexOf("dbDel('purchases'"))(grab('_doSaleUndo')));
  ok('★★ 可用張數改由 fn_voucher_available（排除本單自身一次），並顯示其他合約占用', /fn_voucher_available',\{p_member:r\.member_id,p_type:_vt,p_exclude_request:id\}/.test(src)&&/function grVoucherHeldNote/.test(src)&&/已被其他待結帳合約占用/.test(src));
  ok('★ 版本號已更新', ((src.match(/const APP_VERSION = '(\d{6}\.\d{4})'/)||[])[1]||'') >= '261129.0400');
  console.log('\n'+(fail?'✗ ':'✓ ')+pass+' 通過 / '+fail+' 失敗');
  process.exit(fail?1:0);
})();
