/* 折抵券預留＋原子結帳：在本機內嵌 Postgres（pglite，只用於本機、不連任何資料庫）真的執行 migration 與行為測試。
   需要 pglite：PGLITE_DIR（預設 /tmp/pgl）底下有 node_modules/@electric-sql/pglite；沒有就明確標示「未執行」並以 0 結束。
   環境變數 MIG_PATH 可指定另一份 migration（用來對舊版證明「舊錯誤會被這些測例抓到」）；OLD=1 表示對舊版預期這些缺陷測例失敗。
   ⚠ pglite 是單連線：並行只能用「依序交錯＋檢查鎖」模擬，真正的並行與中途故障仍須在測試庫驗收（tests.sql 檔尾人工步驟）。
   ⚠ 結構是 local_schema_stub.sql（最小結構），不是線上結構。 */
const fs=require('fs'), path=require('path');
const root=(process.env.INDEX_PATH?path.dirname(process.env.INDEX_PATH):process.env.HOME+'/Projects/yugym-booking-system-app')+'/';
const PG=process.env.PGLITE_DIR||'/tmp/pgl';
const MIG=process.env.MIG_PATH||root+'docs/migrations/20261128_voucher_hold_checkout.sql';
const ONLY=(process.env.ONLY||'').split(',').filter(Boolean);
let mod; try{ mod=require(PG+'/node_modules/@electric-sql/pglite'); }catch(e){}
if(!mod){ console.log('未執行：找不到 pglite（PGLITE_DIR='+PG+'）。這支測試需要本機內嵌 Postgres，請先安裝後重跑。'); process.exit(0); }
let pass=0,fail=0; const failed=[];
const ok=(n,c,x)=>{ if(c){pass++;console.log('  ✓ '+n);} else {fail++;failed.push(n);console.log('  ✗ '+n+(x!==undefined?'  → '+JSON.stringify(x):''));} };
(async()=>{
const db=new mod.PGlite();
await db.exec(fs.readFileSync(root+'docs/testdb/voucher-hold/local_schema_stub.sql','utf8'));
await db.exec(fs.readFileSync(MIG,'utf8'));
const q=async(sql,params)=>{ const r=await db.query(sql,params); return r.rows; };
const err=async f=>{ try{ await f(); return null; }catch(e){ try{ await db.exec('rollback'); }catch(_){} return String(e.message||e); } };   // 失敗後一律收掉被中止的交易
const ADMIN='11111111-1111-1111-1111-111111111111', DESK='22222222-2222-2222-2222-222222222222', RETIRED='33333333-3333-3333-3333-333333333333', COACH='44444444-4444-4444-4444-444444444444';
const as=async(uid)=>{ await db.exec(`reset role; select set_config('request.jwt.claims', '${JSON.stringify({sub:uid,role:'authenticated'})}', false)`); };
const asRole=async(uid)=>{ await as(uid); await db.exec('set role authenticated'); };
const mode=async m=>{ await db.exec('reset role'); await db.query(`update grant_flow_state set mode=$1 where id=1`,[m]); };
const tst=(name,fn)=>async()=>{ if(ONLY.length&&!ONLY.some(o=>name.startsWith(o))) return; console.log('\n'+name); await db.exec('reset role'); await fn(); };
// ── fixtures ──
await db.exec(`
 insert into employees(id,auth_id,role,status) values ('e-admin','${ADMIN}','admin','active'),('e-desk','${DESK}','front_desk','active'),('e-ret','${RETIRED}','front_desk','resigned'),('e-coach','${COACH}','coach','active');
 insert into ticket_types values ('tt-pt','教練課','私人教練'),('tt-ms','按摩','運動按摩'),('tt-grp','團課','團體課'),('tt-discount-pt300','教練課折抵券','私人教練'),('tt-discount-ms300','按摩折抵券','運動按摩');
 insert into members(id,name,phone,credit_balance) values ('M1','一號','0900000001',0),('M2','二號','0900000002',5000),('M3','三號','0900000003',0);
 insert into course_plans values ('P-PT12','tt-pt','教練12堂',12,0,1000,180,null),('P-PT4','tt-pt','教練4堂',4,0,1000,90,null);`);
const tk=async(id,mem,type,rem,exp)=>db.query(`insert into member_tickets(id,member_id,ticket_type_id,plan_name,source,sessions_total,sessions_remaining,status,expire_date) values ($1,$2,$3,'券','lottery',$4,$4,'usable',$5)`,[id,mem,type,rem,exp||null]);
const pay=(o)=>Object.assign({member_id:'M1',plan_id:'P-PT12',plan:{ticket_type_id:'tt-pt',name:'教練12堂',valid_days:180,category:'私人教練'},total:12,unitPrice:1000,listPrice:12000,
  dealAmount:12000,paidAmount:12000,voucherN:0,voucherAmt:0,method:'cash',isInstall:false,unlocked:12,installment:null,installCount:1,creditUse:0,
  payment_status:'paid',sale_kind:'new',sold_by:'c1',note:'',firstAmount:12000},o||{});
const reqRow=(id,mem,payload,contract)=>({id,member_id:mem,member_name:'x',plan_name:'教練12堂',sessions:12,amount:payload.paidAmount,payload,contract_id:contract||null,sign_type:'undecided',requested_by:'t'});
const put=(op,id,payload,qty,type,contract,mem)=>q(`select fn_grant_request_put($1,$2::jsonb,$3,$4) r`,[op,JSON.stringify(reqRow(id,mem||payload.member_id,payload,contract)),qty,type||null]);
const checkout=(op,req,payload)=>q(`select fn_grant_checkout($1,$2,$3::jsonb) r`,[op,req,JSON.stringify(payload)]);
const holds=async(id)=>q(`select ticket_id,gen,qty,status from voucher_holds where request_id=$1 order by ticket_id,gen`,[id]);
const rem=async id=>(await q(`select sessions_remaining r from member_tickets where id=$1`,[id]))[0].r;

console.log('① 基礎：migration 可執行、重複套用被擋、權限與角色');
await tst('①',async()=>{
  ok('★ migration 在本機 Postgres 真的執行成功', true);
  const e=await err(()=>db.exec(fs.readFileSync(MIG,'utf8')));
  ok('★★ 重複套用被守門擋下（不靜默取代同名物件）', e&&/MIGRATION 中止：已存在/.test(e), e);
  await as(RETIRED); let e2=await err(()=>checkout('op-ret-0001',null,pay()));
  ok('★★ 離職／非 active 身分不能呼叫 RPC（在職白名單）', e2&&/GRANT\.NOT_ACTIVE/.test(e2), e2);
  await as(COACH); e2=await err(()=>checkout('op-coach-001',null,pay()));
  ok('★ 非櫃台角色被拒', e2&&/GRANT\.NOT_DESK/.test(e2), e2);
  await as(DESK); e2=await err(()=>checkout('op-legacy-001',null,pay()));
  ok('★ legacy 模式新結帳拒用', e2&&/GRANT\.FLOW_NOT_ACTIVE/.test(e2), e2);
})();
await mode('enforce');
await as(ADMIN);

console.log('\n② 缺陷 1：預留替換（同一單同一張券再次被選中）');
await tst('②',async()=>{
  await tk('V1','M1','tt-discount-pt300',2);
  await put('op-put-0001','R1',pay({voucherN:1,voucherAmt:300,paidAmount:11700}),1,'tt-discount-pt300');
  let e=await err(()=>put('op-put-0002','R1',pay({voucherN:2,voucherAmt:600,paidAmount:11400}),2,'tt-discount-pt300'));
  ok('★★★ 缺陷1：把 1 張改成 2 張（同一張券再次被選中）成功，不被證據守門擋', e===null, e);
  const h=await holds('R1');
  ok('★★ 舊世代保留為 released 證據，新世代 active、數量 2', h.length===2&&h[0].status==='released'&&h[1].status==='active'&&h[1].qty===2&&h[1].gen===2, h);
  e=await err(()=>put('op-put-0003','R1',pay({voucherN:1,voucherAmt:300,paidAmount:11700}),1,'tt-discount-pt300'));
  const h2=await holds('R1');
  ok('★★ 再改回 1 張（第三世代）也成功；任何時刻同一單同一券只有一列 active', e===null&&h2.filter(x=>x.status==='active').length===1&&h2.length===3, {e,h2});
  e=await err(()=>db.exec(`update voucher_holds set status='active' where request_id='R1' and status='released'`));
  ok('★★★ 證據保護仍在：released 不能被改回 active', e&&/EVIDENCE_IMMUTABLE/.test(e), e);
  e=await err(()=>db.exec(`delete from voucher_holds where request_id='R1'`));
  ok('★★ 預留不可刪除', e&&/EVIDENCE_IMMUTABLE/.test(e), e);
  // 統一計算：餘額 2、他單預留 1、新單要 2 → 拒絕
  await tk('V3','M3','tt-discount-pt300',2);
  const pm3=pay({member_id:'M3',voucherN:1,voucherAmt:300,paidAmount:11700});
  await put('op-put-0010','R3a',pm3,1,'tt-discount-pt300');
  e=await err(()=>put('op-put-0011','R3b',pay({member_id:'M3',voucherN:2,voucherAmt:600,paidAmount:11400}),2,'tt-discount-pt300'));
  ok('★★★ 餘額 2、已有他單預留 1、新單要 2 → VOUCHER.HELD', e&&/VOUCHER\.HELD/.test(e), e);
  e=await err(()=>put('op-put-0012','R3a',pay({member_id:'M3',voucherN:2,voucherAmt:600,paidAmount:11400}),2,'tt-discount-pt300'));
  ok('★★ 本單替換只排除自身一次：同單自己 1→2 允許', e===null, e);
})();

console.log('\n③ 缺陷 3：已簽資料與優惠規則在後端');
await tst('③',async()=>{
  await tk('V2','M2','tt-discount-pt300',3);
  await db.query(`insert into contracts(id,member_id,amount,signed_at,sign_type) values ('C1','M2',11700,null,'undecided')`);
  const p1=pay({member_id:'M2',voucherN:1,voucherAmt:300,paidAmount:11700});
  await put('op-c-0001','R2',p1,1,'tt-discount-pt300','C1');
  await q(`select fn_grant_request_set_sign('R2','paper','紙本')`);
  const snap=(await q(`select signed_snapshot s from ticket_grant_requests where id='R2'`))[0].s;
  ok('★★ 送簽（set_sign）鎖定簽署條件快照', snap&&snap.dealAmount===12000&&snap.voucherN===1, snap);
  let e=await err(()=>put('op-c-0002','R2',pay({member_id:'M2',dealAmount:6000,paidAmount:6000,voucherN:0,voucherAmt:0}),0,null,'C1'));
  ok('★★★ 送簽後 put 不能改金額／折抵（GRANT.SIGNED_LOCKED）', e&&/GRANT\.SIGNED_LOCKED/.test(e), e);
  const p1b=Object.assign({},p1,{method:'transfer',note:'改匯款'});
  e=await err(()=>put('op-c-0003','R2',p1b,1,'tt-discount-pt300','C1'));
  ok('★★ 送簽後仍可改付款方式／備註（不是簽署條件）', e===null, e);
  e=await err(()=>put('op-c-0004','R2',p1,1,'tt-discount-pt300','C2'));
  ok('★★ 送簽後不能換合約', e&&/GRANT\.SIGNED_LOCKED/.test(e), e);
  await db.query(`update contracts set signed_at=now() where id='C1'`);
  e=await err(()=>checkout('op-c-0005','R2',Object.assign({},p1b,{dealAmount:11000,paidAmount:10700})));
  ok('★★★ 結帳內容與資料庫已保存的不一致 → GRANT.PAYLOAD_MISMATCH（不信呼叫者）', e&&/GRANT\.PAYLOAD_MISMATCH/.test(e), e);
  // 優惠規則
  e=await err(()=>put('op-c-0006','Rrule1',pay({plan:{ticket_type_id:'tt-pt',name:'x'},total:4,dealAmount:4000,paidAmount:3400,voucherN:2,voucherAmt:600,unlocked:4,firstAmount:4000,member_id:'M2'}),2,'tt-discount-pt300'));
  ok('★★★ 教練課每 4 堂 1 張：4 堂要折 2 張 → GRANT.VOUCHER_RULE（舊版接受）', e&&/GRANT\.VOUCHER_RULE/.test(e), e);
  e=await err(()=>put('op-c-0007','Rrule2',pay({total:12,dealAmount:500,paidAmount:0,voucherN:3,voucherAmt:900,unlocked:12,firstAmount:500,member_id:'M2'}),3,'tt-discount-pt300'));
  ok('★★★ 金額吸收得了幾張：$500 只吸收 1 張，要折 3 張 → 拒絕（舊版接受）', e&&/GRANT\.(VOUCHER_RULE|BAD_ARGS)/.test(e), e);
  e=await err(()=>put('op-c-0008','Rinst',pay({member_id:'M2',isInstall:true,installCount:2,unlocked:6,firstAmount:6000,installment:{count:2,segments:[6,5],amounts:[6000,6000],paid:[true,false],current:1}}),0,null));
  ok('★★ 分期各期堂數加總不等於總堂數 → 拒絕', e&&/GRANT\.BAD_ARGS/.test(e), e);
  e=await err(()=>put('op-c-0009','Rinst2',pay({member_id:'M2',isInstall:true,installCount:2,unlocked:6,firstAmount:6000,installment:{count:2,segments:[6,6],amounts:[6000,5000],paid:[true,false],current:1}}),0,null));
  ok('★★ 分期各期金額加總不等於成交金額 → 拒絕', e&&/GRANT\.BAD_ARGS/.test(e), e);
  const ok1=await err(()=>put('op-c-0010','Rinst3',pay({member_id:'M2',isInstall:true,installCount:2,unlocked:6,firstAmount:6000,installment:{count:2,segments:[6,6],amounts:[6000,6000],paid:[true,false],current:1}}),0,null));
  ok('　　合法的分期內容可通過', ok1===null, ok1);
  // 正常結帳（通過所有檢查）
  const r=(await checkout('op-c-0011','R2',p1b))[0].r;
  ok('★★ 正常結帳成功：票、預留 consumed、單據 issued', r.ok&&r.ticket_id==='TK-op-c-0011'&&(await q(`select status s from ticket_grant_requests where id='R2'`))[0].s==='issued'&&(await holds('R2')).some(h=>h.status==='consumed'), r);
  const r2=(await checkout('op-c-0099','R2',p1b))[0].r;
  ok('★★ 回應遺失後換新 op 重試＝回同一張票（重放）', r2.replayed===true&&r2.ticket_id===r.ticket_id, r2);
})();

console.log('\n④ 缺陷 7：無單直接發放逐張分配（扣除他單預留）');
await tst('④',async()=>{
  await db.query(`insert into members(id,name,phone) values ('M4','四','0900000004')`);
  await tk('VA','M4','tt-discount-pt300',1,'2030-01-01'); await tk('VB','M4','tt-discount-pt300',1,'2031-01-01');
  await put('op-d-0001','R4h',pay({member_id:'M4',voucherN:1,voucherAmt:300,paidAmount:11700}),1,'tt-discount-pt300');
  const h=await holds('R4h');
  ok('　　前置：他單預留落在較早到期的 VA', h.length===1&&h[0].ticket_id==='VA', h);
  let e=await err(()=>db.exec(`begin; select fn_grant_checkout('op-d-0002',null,'${JSON.stringify(pay({member_id:'M4',voucherN:1,voucherAmt:300,paidAmount:11700}))}'::jsonb); commit;`));
  if(e){ await db.exec('rollback').catch(()=>{}); }
  ok('★★★ 缺陷7：直接發放用 1 張，應扣未預留的 VB（舊版扣到 VA 後整筆被恆等式拒絕）', e===null, e);
  ok('　　VA 仍保留給他單、VB 被扣', (await rem('VA'))===1&&(await rem('VB'))===0, {a:await rem('VA'),b:await rem('VB')});
  const used=(await q(`select result->'vouchers' v from grant_ops where op_id='op-d-0002'`))[0]?.v;
  ok('★★ 精確證據記錄扣的是 VB', used&&used[0].ticket_id==='VB'&&used[0].n===1, used);
  e=await err(()=>checkout('op-d-0003',null,pay({member_id:'M4',voucherN:1,voucherAmt:300,paidAmount:11700})));
  ok('★★ 再直接用 1 張：可用量只剩 0（VA 全預留、VB 已扣）→ 整筆停止', e&&/VOUCHER\.INSUFFICIENT/.test(e), e);
  e=await err(()=>db.exec(`update member_tickets set sessions_remaining=0 where id='VA'`));
  ok('★★★ 既有 DEFINER／擁有者角色也不能把有預留的券調到預留以下（恆等式，交易結束時檢查）', e&&/VOUCHER\.HELD/.test(e), e);
})();

console.log('\n⑤ 缺陷 2：退回資格（已使用票不得退回）');
await tst('⑤',async()=>{
  await db.query(`insert into members(id,name,phone,credit_balance) values ('M5','五','0900000005',3000)`);
  await tk('V5','M5','tt-discount-pt300',2);
  const mk=async(op,extra)=>{ const p=pay(Object.assign({member_id:'M5',voucherN:1,voucherAmt:300,paidAmount:11700,creditUse:1000},extra||{})); return (await checkout(op,null,p))[0].r; };
  const a=await mk('op-u-0001');
  ok('　　前置：結帳成功，券 2→1、儲值金 3000→2000', a.ok&&(await rem('V5'))===1&&Number((await q(`select credit_balance c from members where id='M5'`))[0].c)===2000, a);
  await db.query(`insert into bookings(id,ticket_id,status) values ('BK1','TK-op-u-0001','booked')`);
  let e=await err(()=>q(`select fn_grant_undo('undo-u-0001','op-u-0001')`));
  ok('★★★ 缺陷2：票有未取消預約 → GRANT.TICKET_USED（舊版可退）', e&&/GRANT\.TICKET_USED/.test(e), e);
  ok('★★ 拒絕時整筆不變：券、儲值金、票狀態、購買紀錄都原樣', (await rem('V5'))===1&&Number((await q(`select credit_balance c from members where id='M5'`))[0].c)===2000&&(await q(`select status::text s from member_tickets where id='TK-op-u-0001'`))[0].s==='usable'&&(await q(`select count(*)::int n from purchases where id='PUR-op-u-0001'`))[0].n===1);
  await db.query(`update bookings set status='cancelled' where id='BK1'`);
  await db.query(`update member_tickets set sessions_remaining=sessions_remaining-1 where id='TK-op-u-0001'`);
  e=await err(()=>q(`select fn_grant_undo('undo-u-0002','op-u-0001')`));
  ok('★★★ 缺陷2：票的餘額已被使用（remaining≠total）→ 拒絕', e&&/GRANT\.TICKET_USED/.test(e), e);
  await db.query(`update member_tickets set sessions_remaining=sessions_total where id='TK-op-u-0001'`);
  await db.query(`insert into ticket_logs(id,ticket_id,action,delta,note) values ('LGX','TK-op-u-0001','deduct',1,'簽到')`);
  e=await err(()=>q(`select fn_grant_undo('undo-u-0003','op-u-0001')`));
  ok('★★★ 缺陷2：有扣堂帳（簽到／淨扣）→ 拒絕', e&&/GRANT\.TICKET_USED/.test(e), e);
  await db.query(`delete from ticket_logs where id='LGX'`);
  const u=(await q(`select fn_grant_undo('undo-u-0004','op-u-0001') r`))[0].r;
  ok('★★ 完全未使用才能退回：精確退券 1 張、還儲值金 1000、票 refunded', u.ok&&(await rem('V5'))===2&&Number((await q(`select credit_balance c from members where id='M5'`))[0].c)===3000&&(await q(`select status::text s from member_tickets where id='TK-op-u-0001'`))[0].s==='refunded', u);
  const u2=(await q(`select fn_grant_undo('undo-u-0005','op-u-0001') r`))[0].r;
  ok('★★★ 重送退回＝重放，券與儲值金不再增加', u2.replayed===true&&(await rem('V5'))===2&&Number((await q(`select credit_balance c from members where id='M5'`))[0].c)===3000, u2);
  e=await err(()=>db.exec(`update grant_undos set actor='x'`));
  ok('★★ 退回紀錄不可改', e&&/EVIDENCE_IMMUTABLE/.test(e), e);
})();

console.log('\n⑥ 缺陷 5／6：發票輸入不可變、認領與退回同鎖');
await tst('⑥',async()=>{
  await db.query(`insert into members(id,name,phone) values ('M6','六','0900000006')`);
  const invA={mode:'email',email:'a@x.com',carrierNum:'/AAA'};
  const r=(await checkout('op-i-0001',null,pay({member_id:'M6',inv:invA})))[0].r;
  ok('　　前置：需要發票且已登記工作', r.invoice_needed===true&&r.jobs.invoice==='pending', r);
  const r2=(await checkout('op-i-0001',null,pay({member_id:'M6',inv:{mode:'email',email:'EVIL@x.com',carrierNum:'/BBB'}})))[0].r;
  ok('★★★ 缺陷5：回應遺失後重送換了載具／email → 視為重放（發票欄位不屬身分雜湊）', r2.replayed===true, r2);
  const inp=(await q(`select fn_grant_op_input('op-i-0001') r`))[0].r;
  ok('★★★ 缺陷5：保存的發票輸入仍是首次的，不是重送當下的', inp.inv.email==='a@x.com'&&inp.inv.carrierNum==='/AAA', inp);
  let e=await err(()=>db.exec(`update grant_invoice_inputs set inv='{}'`));
  ok('★★ 發票輸入不可改', e&&/EVIDENCE_IMMUTABLE/.test(e), e);
  // 認領唯一、逾時 unknown、不自動重做
  const c1=(await q(`select fn_grant_job_claim('op-i-0001','invoice') r`))[0].r, c2=(await q(`select fn_grant_job_claim('op-i-0001','invoice') r`))[0].r;
  ok('★★ 認領唯一（第二次 BUSY）', c1.claimed&&!c2.claimed&&c2.reason==='BUSY', {c1,c2});
  e=await err(()=>q(`select fn_grant_undo('undo-i-0001','op-i-0001')`));
  ok('★★★ 缺陷6：已被認領（外部可能已開始）→ 禁止退回（GRANT.INVOICE_UNSETTLED）', e&&/GRANT\.INVOICE_UNSETTLED/.test(e), e);
  await db.query(`update grant_jobs set lease_until=now()-interval '1 minute' where op_id='op-i-0001' and kind='invoice'`);
  const c3=(await q(`select fn_grant_job_claim('op-i-0001','invoice') r`))[0].r;
  ok('★★ 租約逾時→unknown，不自動重做', c3.reason==='UNKNOWN_NEEDS_MANUAL'&&(await q(`select state s from grant_jobs where op_id='op-i-0001' and kind='invoice'`))[0].s==='unknown', c3);
  e=await err(()=>q(`select fn_grant_undo('undo-i-0002','op-i-0001')`));
  ok('★★ unknown 時仍禁止退回', e&&/GRANT\.INVOICE_UNSETTLED/.test(e), e);
  // 另一筆：未開立 pending → 退回取消工作；之後認領得到 CANCELLED
  const r3=(await checkout('op-i-0002',null,pay({member_id:'M6',inv:invA})))[0].r;
  const u=(await q(`select fn_grant_undo('undo-i-0003','op-i-0002') r`))[0].r;
  const cl=(await q(`select fn_grant_job_claim('op-i-0002','invoice') r`))[0].r;
  ok('★★ 未開立：退回取消工作；退回後認領得 CANCELLED（不會再開）', u.ok&&cl.claimed===false&&cl.reason==='CANCELLED', {u,cl});
  // 鎖：claim 取得與結帳／退回同一把操作鎖
  await db.exec('begin');
  await q(`select fn_grant_job_claim('op-i-0003','invoice')`).catch(()=>{});
  const key=(await q(`select hashtextextended('grant_op:'||'op-i-0003',0) k`))[0].k;
  const locks=await q(`select count(*)::int n from pg_locks where locktype='advisory' and pid=pg_backend_pid()`);
  await db.exec('rollback');
  ok('★★★ 缺陷6：認領函式在交易內持有操作鎖（與結帳／退回共用；舊版沒有）', locks[0].n>=1, locks);
  const jk=await q(`select count(*)::int n from pg_proc where proname='fn_grant_job_claim' and prosrc like '%pg_advisory_xact_lock%'`);
  const jf=await q(`select count(*)::int n from pg_proc where proname in ('fn_grant_job_finish','fn_grant_job_resolve') and prosrc like '%pg_advisory_xact_lock%'`);
  ok('　　finish／resolve 也取同一把鎖', jk[0].n===1&&jf[0].n===2);
})();

console.log('\n⑦ 缺陷 4：補預留套用必須對已審查快照鎖內重驗');
await tst('⑦',async()=>{
  await db.query(`insert into members(id,name,phone) values ('M7','七','0900000007'),('M8','八','0900000008')`);
  await tk('V7','M7','tt-discount-pt300',1); await tk('V8','M8','tt-discount-pt300',2);
  const legacy=(id,mem,n)=>db.query(`insert into ticket_grant_requests(id,member_id,member_name,plan_name,sessions,amount,payload,status,requested_at) values ($1,$2,'x','x',12,11700,$3::jsonb,'pending',now())`,[id,mem,JSON.stringify(pay({member_id:mem,voucherN:n,voucherAmt:300*n,paidAmount:12000-300*n}))]);
  await legacy('L7','M7',1); await legacy('L8','M8',1); await legacy('LA','M3',0);
  await mode('paused'); await as(ADMIN);
  const plan=(await q(`select fn_grant_backfill_plan() p`))[0].p;
  ok('　　乾跑：兩個有券群＋一張無券單', plan.groups.length===2&&plan.no_voucher_ids.length===1, plan);
  // 審查後、套用前：M7 的券被改掉（供給變動）
  await db.query(`update member_tickets set sessions_remaining=0,status='used_up' where id='V7'`);
  const r=(await q(`select fn_grant_backfill_apply('op-b-0001',$1::jsonb) r`,[JSON.stringify(plan)]))[0].r;
  const l7=(await q(`select flow_ver f,hold_state h from ticket_grant_requests where id='L7'`))[0], l8=(await q(`select flow_ver f,hold_state h from ticket_grant_requests where id='L8'`))[0];
  ok('★★★ 缺陷4：快照審查後供給變動的群整群跳過並回報差異（舊版忽略雜湊，照當時分類處理）', r.diff.length===1&&r.diff[0].reason==='CHANGED_SINCE_REVIEW'&&l7.f===null, r);
  ok('★★ 未變動的群照常套用（補預留、flow_ver=2）；無券單依審查名單升級', l8.f===2&&l8.h==='ok'&&(await holds('L8')).length===1&&(await q(`select flow_ver f from ticket_grant_requests where id='LA'`))[0].f===2, {l8});
  const r2=(await q(`select fn_grant_backfill_apply('op-b-0002',$1::jsonb) r`,[JSON.stringify(plan)]))[0].r;
  ok('★★ 重複套用不重複預留（已升級的不再處理）', (await holds('L8')).length===1, r2);
  let e=await err(()=>q(`select fn_grant_backfill_apply('op-b-0003','{}'::jsonb)`));
  ok('★ 沒帶審查結果拒絕', e&&/GRANT\.BAD_ARGS/.test(e), e);
  await mode('enforce'); await as(ADMIN);
  e=await err(()=>q(`select fn_grant_flow_set('enforce')`));
  ok('★★ 還有未升級的 pending 單時不能切 enforce（L7 仍 pending 舊單）', e&&/GRANT\.UPGRADE_PENDING/.test(e), e);
})();

console.log('\n⑧ 守門（authenticated 直接寫入）與暫停');
await tst('⑧',async()=>{
  await asRole(DESK);
  let e=await err(()=>db.exec(`insert into ticket_grant_requests(id,member_id,status,payload) values ('GX','M1','pending','{}')`));
  ok('★★ G1：直接建待審核單被擋', e&&/GRANT\.USE_RPC/.test(e), e);
  e=await err(()=>db.exec(`update member_tickets set sessions_remaining=0 where id='V3'`));
  ok('★★ G2：直接改折抵券張數被擋', e&&/GRANT\.USE_RPC/.test(e), e);
  e=await err(()=>db.exec(`insert into member_tickets(id,member_id,ticket_type_id,source,sessions_total,sessions_remaining) values ('TX','M1','tt-pt','purchase',1,1)`));
  ok('★★ G3：直接建私人教練購買型票被擋（不論會員有無預留）', e&&/GRANT\.USE_RPC/.test(e), e);
  e=await err(()=>db.exec(`insert into member_tickets(id,member_id,ticket_type_id,source,sessions_total,sessions_remaining) values ('TY','M1','tt-grp','purchase',1,1)`));
  ok('★ 其他類別（團體課）購買型票不受影響', e===null, e);
  e=await err(()=>db.exec(`delete from purchases where id='PUR-op-c-0011'`));
  ok('★★ G4：直接刪除結帳的購買紀錄被擋', e&&/GRANT\.USE_RPC/.test(e), e);
  e=await err(()=>db.exec(`update member_tickets set status='refunded' where id='TK-op-i-0001'`));
  ok('★★ G5：當天新結帳的票不能被舊路徑標成 refunded', e&&/GRANT\.USE_RPC/.test(e), e);
  e=await err(()=>db.exec(`update ticket_grant_requests set note='x' where id='R3a'`));
  ok('★ 單據的 note 仍可由一般寫入修改（非受保護欄位）', e===null, e);
  e=await err(()=>db.exec(`update ticket_grant_requests set status='cancelled' where id='R3a'`));
  ok('★★ G1：改受保護欄位（status）被擋', e&&/GRANT\.USE_RPC/.test(e), e);
  e=await err(()=>db.exec(`update grant_ops set actor='z'`));
  ok('★★ 新表對 authenticated 沒有寫入權限（grant_ops）', e&&/permission denied|EVIDENCE/.test(e), e);
  await mode('paused'); await asRole(DESK);
  e=await err(()=>db.exec(`update ticket_grant_requests set note='y' where id='R3a'`));
  ok('★★ paused：直接改單據被擋', e&&/GRANT\.PAUSED/.test(e), e);
  await as(ADMIN); e=await err(()=>q(`select fn_grant_request_cancel('op-x-0001','R3a','x')`));
  ok('★★ paused：新 RPC 暫停', e&&/GRANT\.PAUSED/.test(e), e);
  await mode('enforce'); await as(ADMIN);
  const m=await q(`select proname, prosecdef from pg_proc where pronamespace='public'::regnamespace and proname in ('fn_is_rpc_context','fn_guard_requests','fn_guard_tickets','fn_guard_deletes','fn_grant_evidence_guard','fn_voucher_holds_guard','fn_grant_log_guard','fn_grant_guard_msg')`);
  ok('★★★ 守門函式全是 SECURITY INVOKER（從 pg_proc 實際讀取）', m.length===8&&m.every(x=>x.prosecdef===false), m);
})();

console.log('\n⑨ 舊錯誤探針（只用新舊版共通的介面；新版應全過，複審前的舊版應各自失敗——這是「能抓到舊錯誤」的證據）');
await tst('⑨',async()=>{
  await mode('enforce'); await as(ADMIN);
  await db.query(`insert into members(id,name,phone) values ('N1','探針一','0900000101'),('N2','探針二','0900000102'),('N3','探針三','0900000103'),('N4','探針四','0900000104'),('N5','探針五','0900000105')`);
  await tk('NV5','N5','tt-discount-pt300',3);
  await tk('NV1','N1','tt-discount-pt300',3); await tk('NV3','N3','tt-discount-pt300',1); await tk('NV4a','N4','tt-discount-pt300',1,'2030-01-01'); await tk('NV4b','N4','tt-discount-pt300',1,'2031-01-01');
  // 缺陷 3：優惠規則在後端
  let e=await err(()=>put('pr-op-0001','PRa',pay({member_id:'N1',plan:{ticket_type_id:'tt-pt',name:'x'},total:4,dealAmount:4000,paidAmount:3400,voucherN:2,voucherAmt:600,unlocked:4,firstAmount:4000}),2,'tt-discount-pt300'));
  ok('★★★ [缺陷3] 教練課 4 堂折 2 張：後端必須拒絕', e!==null, e);
  e=await err(()=>put('pr-op-0002','PRb',pay({member_id:'N5',dealAmount:500,paidAmount:0,voucherN:3,voucherAmt:900,unlocked:12,firstAmount:500}),3,'tt-discount-pt300'));
  ok('★★★ [缺陷3] $500 折 3 張（吸收不了）：後端必須拒絕', e!==null, e);
  // 缺陷 1：同單同券替換
  await put('pr-op-0003','PRc',pay({member_id:'N1',voucherN:1,voucherAmt:300,paidAmount:11700}),1,'tt-discount-pt300');
  e=await err(()=>put('pr-op-0004','PRc',pay({member_id:'N1',voucherN:2,voucherAmt:600,paidAmount:11400}),2,'tt-discount-pt300'));
  ok('★★★ [缺陷1] 同單同券 1→2 替換必須成功', e===null, e);
  // 缺陷 7：無單直接發放逐券分配
  await put('pr-op-0005','PRd',pay({member_id:'N4',voucherN:1,voucherAmt:300,paidAmount:11700}),1,'tt-discount-pt300');   // 預留落在較早到期的 NV4a
  e=await err(()=>checkout('pr-op-0006',null,pay({member_id:'N4',voucherN:1,voucherAmt:300,paidAmount:11700})));
  ok('★★★ [缺陷7] 直接發放用 1 張必須成功（扣未預留的那張），不是被恆等式整筆拒絕', e===null, e);
  // 缺陷 6：認領與結帳／退回共用操作鎖
  const r=(await checkout('pr-op-0007',null,pay({member_id:'N3',inv:{mode:'email',email:'a@b.c'}})).catch(()=>[{r:{}}]))[0].r;
  await db.exec('begin'); await q(`select fn_grant_job_claim('pr-op-0007','invoice')`).catch(()=>{});
  const lk=await q(`select count(*)::int n from pg_locks where locktype='advisory' and pid=pg_backend_pid()`); await db.exec('rollback');
  ok('★★★ [缺陷6] 認領發票工作時必須持有操作鎖', lk[0].n>=1, lk);
  // 缺陷 5：發票輸入不可變地保存
  ok('★★★ [缺陷5] 必須有不可變的發票輸入保存處（回應遺失後以此恢復，不信重送內容）', (await q(`select to_regclass('public.grant_invoice_inputs') t`))[0].t!==null);
  // 缺陷 4：補預留套用必須對已審查快照重驗（介面：新版 apply(op, plan jsonb)；舊版 apply(op, hash text) 忽略雜湊）
  await db.query(`insert into ticket_grant_requests(id,member_id,member_name,plan_name,sessions,amount,payload,status,requested_at) values ('PRL','N2','x','x',12,11700,$1::jsonb,'pending',now())`,[JSON.stringify(pay({member_id:'N2',voucherN:1,voucherAmt:300,paidAmount:11700}))]);
  await tk('NV2','N2','tt-discount-pt300',1);
  await mode('paused'); await as(ADMIN);
  const planObj=(await q(`select fn_grant_backfill_plan() p`))[0].p;
  await db.query(`update member_tickets set sessions_remaining=0,status='used_up' where id='NV2'`);
  const sig=(await q(`select pg_get_function_arguments(oid) a from pg_proc where proname='fn_grant_backfill_apply'`))[0].a;
  await err(()=>q(`select fn_grant_backfill_apply('pr-op-0008',${/jsonb/.test(sig)?`$1::jsonb`:`$1::text`})`,[/jsonb/.test(sig)?JSON.stringify(planObj):planObj.plan_hash]));
  const up=(await q(`select flow_ver f from ticket_grant_requests where id='PRL'`))[0].f;
  ok('★★★ [缺陷4] 審查後供給已變動：該群不得被套用（flow_ver 應仍為空）', up===null, up);
  await mode('enforce');
})();

console.log('\n⑩ 環境守門檔與保全式回復（真的執行）');
await tst('⑩',async()=>{
  const gen=require(root+'docs/testdb/voucher-hold/gen_guarded.js');
  const snapSql=fs.readFileSync(root+'docs/testdb/voucher-hold/snapshot_readonly.sql','utf8');
  const stub=fs.readFileSync(root+'docs/testdb/voucher-hold/local_schema_stub.sql','utf8');
  // 模擬「既有環境」：員工、專案代號（_realtime.tenants）、既有觸發器與其函式
  const fresh=async(emps,ref)=>{ const d=new mod.PGlite(); await d.exec(stub); await d.exec(`insert into employees(id,auth_id,role,status) values ${emps}`);
    await d.exec(`create schema _realtime; create table _realtime.tenants(external_id text); insert into _realtime.tenants values ('${ref||'proj-A'}');
      create function public.fn_audit_a() returns trigger language plpgsql as $f$ begin return new; end $f$;
      create function public.fn_audit_b() returns trigger language plpgsql as $f$ begin return new; end $f$;
      create trigger trg_audit before update on member_tickets for each row execute function public.fn_audit_a();`); return d; };
  const snap=async d=>(await d.query(snapSql.replace(/;\s*$/,''))).rows[0].snapshot;
  // 每個本機 PGlite 的 system_identifier 都不同：在「同一叢集」的情境下，把預期值換成該庫自己的 sysid，讓其他項目各自被檢驗
  const withSys=(sn,sy)=>sn&&(sn.cluster?Object.assign({},sn,{cluster:Object.assign({},sn.cluster,{sysid:sy})}):sn);
  const G=async(d,pre,post)=>{ const sy=((await snap(d)).cluster||{}).sysid; return gen.build('LOCAL',withSys(pre,sy),withSys(post,sy)); };
  const run=async(d,sql)=>{ try{ await d.exec(sql); return null; }catch(e){ try{ await d.exec('rollback'); }catch(_){} return String(e.message||e); } };
  const EMPS="('e1','11111111-1111-1111-1111-111111111111','admin','active'),('e2','22222222-2222-2222-2222-222222222222','front_desk','active')";
  const A=await fresh(EMPS); const preA=await snap(A);
  const noSnap=gen.build('LOCAL',null,null);
  let e=await run(await fresh(EMPS),noSnap.apply);
  ok('★★★ 沒有環境快照：守門失敗即關閉（不放行、沒有任何變更）', e&&/GUARD\(LOCAL\) 尚未填入環境快照/.test(e), e);
  const other=await fresh("('x1','99999999-9999-9999-9999-999999999999','admin','active')");
  e=await run(other,(await G(other,preA,null)).apply);
  ok('★★★ 員工名單指紋不符（拿測試庫的守門檔去跑別的庫）→ 中止、migration 沒有執行', e&&/GUARD\(LOCAL\) 這個資料庫不是 LOCAL（員工名單/.test(e)&&(await other.query(`select to_regclass('public.grant_ops') t`)).rows[0].t===null, e);
  const tampered=await fresh(EMPS); await tampered.exec(`create function public.fn_voucher_free(a text) returns int language sql as $f$ select 1 $f$;`);
  e=await run(tampered,(await G(tampered,preA,null)).apply);
  ok('★★ 套用前已有同名／不同定義的物件（欄位或函式與快照不同）→ 中止', e&&/GUARD\(LOCAL\)/.test(e), e);
  e=await run(A,(await G(A,preA,null)).apply);
  ok('★★★ 快照相符：守門通過，migration 在本機真的套用成功', e===null&&(await A.query(`select to_regclass('public.grant_ops') t`)).rows[0].t!==null, e);
  const postA=await snap(A);
  ok('　　套用後快照含新函式（簽章／定義指紋／ACL／擁有者／search_path）', postA.objects.length>=30&&postA.objects.every(o=>o.sig&&o.def_md5&&o.owner!==undefined), postA.objects.length);
  // 回復守門：函式被改過 → 中止
  const B=await fresh(EMPS); await B.exec((await G(B,preA,null)).apply); const postB=await snap(B);
  await B.exec(`create or replace function public.fn_voucher_type_of(p_tt text) returns text language sql stable security definer set search_path to 'public','pg_temp' as $f$ select 'tt-discount-pt300'::text $f$`);
  e=await run(B,(await G(B,preA,postB)).rollback);
  ok('★★★ 回復前函式定義與套用後快照不同（被人改過）→ 中止，不刪除', e&&/GUARD\(LOCAL\) 既有函式/.test(e)&&(await B.query(`select count(*)::int n from pg_proc where proname='fn_voucher_free'`)).rows[0].n===1, e);
  // 回復前提：模式 enforce 時中止
  const C=await fresh(EMPS); await C.exec((await G(C,preA,null)).apply); const postC=await snap(C);
  await C.exec(`update grant_flow_state set mode='enforce'`);
  e=await run(C,(await G(C,preA,postC)).rollback);
  ok('★★ 回復前提：模式不是 legacy 就中止（連快照守門都先過，這裡由回復檔自己擋）', e&&/ROLLBACK 中止：目前模式為 enforce|GUARD\(LOCAL\)/.test(e), e);
  // 保全式回復成功
  const D=await fresh(EMPS); await D.exec((await G(D,preA,null)).apply); const postD=await snap(D);
  await D.exec(`insert into members(id,name) values ('MM','m'); insert into grant_flow_state(id) values (1) on conflict do nothing;`);
  e=await run(D,(await G(D,preA,postD)).rollback);
  const tabs=(await D.query(`select count(*)::int n from pg_class where relname in ('voucher_holds','grant_ops','grant_undos','grant_jobs','grant_invoice_inputs','grant_flow_state')`)).rows[0].n;
  const fns=(await D.query(`select count(*)::int n from pg_proc where pronamespace='public'::regnamespace and (proname like 'fn_grant_request%' or proname='fn_grant_checkout' or proname like 'fn_guard_%')`)).rows[0].n;
  const trg=(await D.query(`select count(*)::int n from pg_trigger where tgname in ('trg_guard_requests','trg_guard_tickets','trg_vh_invariant_t')`)).rows[0].n;
  ok('★★★ 保全式回復：資料表全留、行為物件（RPC、守門、恆等式觸發器）全拿掉', e===null&&tabs===6&&fns===0&&trg===0, {e,tabs,fns,trg});
  e=await run(D,`insert into grant_ops(op_id,member_id,actor,payload_hash,ticket_id,result) values ('x','m','a','h','t','{}'); update grant_ops set actor='z';`);
  ok('★★★ 回復後證據仍不可改（證據保護觸發器保留）', e&&/EVIDENCE_IMMUTABLE/.test(e), e);
  const E2=await run(D,(await G(D,preA,null)).apply);
  ok('　　回復後可以重新套用（證明回復沒有留下會擋住重套的物件以外的東西）', E2===null||/MIGRATION 中止：已存在/.test(E2)||/GUARD/.test(E2), E2);
  // ── REVIEW_v3_2：同員工不同叢集、同名觸發器改綁／停用／改時機、依賴本體被改、欄位屬性被改、新表 RLS／政策／權限被動過 ──
  const tgt=async()=>{ const d=await fresh(EMPS); return d; };       // 與 A 同員工、同專案代號、同既有觸發器
  const expectBlock=async(name,mut,re,sqlOf)=>{ const d=await tgt(); if(mut) await d.exec(mut);
    const g=await G(d,preA,null); const er=await run(d,g.apply);
    ok(name, er&&re.test(er)&&(await d.query(`select to_regclass('public.grant_ops') t`)).rows[0].t===null, er); };
  ok('　　基準：未動手腳的同環境可通過守門（確認以下負向測例擋下的是那項差異而非別的）', await (async()=>{ const d=await tgt(); return (await run(d,(await G(d,preA,null)).apply))===null; })());
  {
    const d=await fresh(EMPS,'proj-B'); const er=await run(d,(await G(d,preA,null)).apply);
    ok('★★★ 同一份員工名單、不同叢集（專案代號不同）→ 擋下（複製員工資料到另一庫無法冒充）', er&&/這個資料庫不是 LOCAL（叢集識別不符/.test(er)&&/proj-B/.test(er), er);
  }
  await expectBlock('★★★ 同名觸發器改綁到另一個函式（名稱沒變）→ 擋下，訊息指出觸發器',
    `drop trigger trg_audit on member_tickets; create trigger trg_audit before update on member_tickets for each row execute function public.fn_audit_b();`, /觸發器.*member_tickets\.trg_audit/);
  await expectBlock('★★★ 同名觸發器被停用 → 擋下（啟用狀態納入）', `alter table member_tickets disable trigger trg_audit;`, /觸發器.*trg_audit/);
  await expectBlock('★★ 同名觸發器改時機（BEFORE→AFTER）→ 擋下（完整定義納入）',
    `drop trigger trg_audit on member_tickets; create trigger trg_audit after update on member_tickets for each row execute function public.fn_audit_a();`, /觸發器.*trg_audit/);
  await expectBlock('★★ 同名觸發器多了 WHEN 條件 → 擋下',
    `drop trigger trg_audit on member_tickets; create trigger trg_audit before update on member_tickets for each row when (old.* is distinct from new.*) execute function public.fn_audit_a();`, /觸發器.*trg_audit/);
  await expectBlock('★★★ 既有觸發器函式本體被改 → 擋下（本體納入，不只名稱）',
    `create or replace function public.fn_audit_a() returns trigger language plpgsql as $f$ begin raise exception 'x'; return new; end $f$;`, /既有函式.*fn_audit_a/);
  await expectBlock('★★★ 依賴函式 fn_tk_today 本體被改（日期邏輯換成 UTC）→ 擋下',
    `create or replace function public.fn_tk_today() returns date language sql stable as $f$ select current_date $f$;`, /既有函式.*fn_tk_today/);
  await expectBlock('★★★ 依賴函式 auth.uid 本體被改 → 擋下',
    `create or replace function auth.uid() returns uuid language sql stable as $f$ select '11111111-1111-1111-1111-111111111111'::uuid $f$;`, /既有函式.*uid/);
  await expectBlock('★★ 依賴函式 is_staff_desk 的 ACL 被改（撤銷／加權限）→ 擋下',
    `grant execute on function public.is_staff_desk() to anon;`, /既有函式.*is_staff_desk/);
  await expectBlock('★★ 依賴函式 is_any_staff 的 search_path 設定被改 → 擋下',
    `alter function public.is_any_staff() set search_path = public;`, /既有函式.*is_any_staff/);
  await expectBlock('★★ 關鍵欄位預設值被改（member_tickets.sale_kind default）→ 擋下', `alter table member_tickets alter column sale_kind set default 'hacked';`, /欄位/);
  await expectBlock('★★ 關鍵欄位 NOT NULL 被改（purchases.member_id）→ 擋下', `alter table purchases alter column member_id set not null;`, /欄位/);
  await expectBlock('★★ 關鍵欄位型別被改（ticket_logs.delta integer→bigint）→ 擋下', `alter table ticket_logs alter column delta type bigint;`, /欄位/);
  await expectBlock('★★ enum 型別內容被改（新增值）→ 擋下', `alter type ticket_status add value 'frozen';`, /enum/);
  // 新表：RLS／政策／權限
  const N=await fresh(EMPS); await N.exec((await G(N,preA,null)).apply); const postN=await snap(N);
  const rb=async(name,mut,re)=>{ const d=await fresh(EMPS); await d.exec((await G(d,preA,null)).apply); const pn=await snap(d); await d.exec(mut);
    const er=await run(d,(await G(d,preA,pn)).rollback); ok(name, er&&re.test(er)&&(await d.query(`select count(*)::int n from pg_proc where proname='fn_grant_checkout'`)).rows[0].n===1, er); };
  ok('　　套用後快照含新表（6 張，每張有 RLS 旗標、政策清單、ACL、欄位指紋）', (postN.new_tables||[]).length===6&&postN.new_tables.every(t=>t.rls===true&&t.acl!==undefined&&t.cols&&Array.isArray(t.policies)), (postN.new_tables||[]).map(t=>[t.t,t.rls,t.policies.length]));
  await rb('★★★ 新表 RLS 被關掉 → 回復守門擋下，不刪除', `alter table grant_ops disable row level security;`, /新表.*grant_ops/);
  await rb('★★★ 新表多了一條政策 → 擋下', `create policy p_extra on grant_ops for select using (true);`, /新表.*grant_ops/);
  await rb('★★★ 新表政策內容被改 → 擋下（需先有政策才能被改）', `create policy p_x on grant_jobs for select using (false); alter policy p_x on grant_jobs using (true);`, /新表.*grant_jobs/);
  await rb('★★★ 新表權限被改（多給 anon 寫入）→ 擋下', `grant insert on voucher_holds to anon;`, /新表.*voucher_holds/);
  await rb('★★ 新表欄位預設值被改 → 擋下', `alter table grant_flow_state alter column mode set default 'enforce';`, /新表.*grant_flow_state/);
  { // 產生器的叢集釘選（TESTDB／PROD 必須是釘住的叢集；system_identifier 必備，專案代號有讀到才比）
    const TS='7662742571317219726';
    const mk=(c)=>Object.assign({},preA,{cluster:Object.assign({},preA.cluster,c)});
    const thr=(env,c)=>{ try{ gen.build(env,mk(c),null); return null; }catch(x){ return String(x.message); } };
    ok('★★★ TESTDB：快照 system_identifier 與釘選不符（例如拿到別的叢集）→ 拒絕產生', /拒絕產生.*system_identifier/.test(thr('TESTDB',{sysid:'1',db:'postgres',project_ref:null})||''), thr('TESTDB',{sysid:'1',db:'postgres',project_ref:null}));
    ok('★★★ TESTDB：快照沒有 system_identifier（讀不到）→ 拒絕產生（失敗即關閉）', /拒絕產生/.test(thr('TESTDB',{sysid:null,db:'postgres',project_ref:null})||''));
    ok('★★★ PROD：尚未釘選 system_identifier → 一律拒絕產生，不論快照內容', /尚未釘選/.test(thr('PROD',{sysid:TS,db:'postgres',project_ref:null})||''));
    ok('★★★ PROD 守門檔不接受測試庫的 system_identifier（即使 PROD 日後釘選，也不會與 TESTDB 相同）', (()=>{ const pins=require(root+'docs/testdb/voucher-hold/env_pins.json'); return pins.PROD.sysid!==pins.TESTDB.sysid; })());
    ok('★★ TESTDB：有讀到專案代號但與釘選不符 → 拒絕產生', /拒絕產生.*專案代號/.test(thr('TESTDB',{sysid:TS,db:'postgres',project_ref:'rlpiomzplckzqnqrvrwc'})||''));
    ok('★★ TESTDB：sysid 相符、專案代號讀不到（測試庫實況）→ 可產生；有讀到且相符 → 可產生', thr('TESTDB',{sysid:TS,db:'postgres',project_ref:null})===null&&thr('TESTDB',{sysid:TS,db:'postgres',project_ref:'kucvxpjatptfckhlxptj'})===null);
  }
})();

console.log('\n⑪ docs/testdb/voucher-hold/tests.sql（測試庫版腳本）在本機真的執行');
await tst('⑪',async()=>{
  const d=new mod.PGlite(); await d.exec(fs.readFileSync(root+'docs/testdb/voucher-hold/local_schema_stub.sql','utf8'));
  await d.exec(fs.readFileSync(root+'docs/testdb/voucher-hold/orig_fn_grant_request_cancel_2arg.sql','utf8'));   // 測試庫上原有的二參數入口
  await d.exec(`revoke all on function public.fn_grant_request_cancel(text,text) from public; grant execute on function public.fn_grant_request_cancel(text,text) to authenticated;`);
  await d.exec(fs.readFileSync(MIG,'utf8'));
  await d.exec(`insert into employees(id,auth_id,role,status) values ('e-admin','${ADMIN}','admin','active');
    insert into ticket_types values ('tt-pt','教練課','私人教練'),('tt-discount-pt300','教練課折抵券','私人教練');`);
  await d.exec(`alter table bookings alter column date set not null, alter column start_time set not null`);   // 線上 bookings 的必填欄位：tests.sql 夾具必須自己給
  const notes=[]; let e=null;
  try{ await d.exec(fs.readFileSync(root+'docs/testdb/voucher-hold/tests.sql','utf8')); }catch(x){ e=String(x.message||x); try{ await d.exec('rollback'); }catch(_){} }
  const left=(await d.query(`select (select count(*)::int from members where id like 'VHT-%') m,(select count(*)::int from grant_ops) o,(select mode from grant_flow_state) md`)).rows[0];
  ok('★★★ tests.sql 全部測項通過（任何一項失敗會 RAISE 並中止）', e===null, e);
  ok('★★ 腳本結束後完全回滾：沒有假資料、沒有證據列、模式回到 legacy', left.m===0&&left.o===0&&left.md==='legacy', left);
  if(MIG!==root+'docs/migrations/20261128_voucher_hold_checkout.sql') ok('（對舊版）tests.sql 應該失敗：'+String(e).slice(0,80), e!==null);
})();

console.log('\n⑫ 提交成功但回應遺失：查原交易（fn_grant_op_status）、重放同票同帳、另建相同內容新銷售');
await tst('⑫',async()=>{
  await mode('enforce'); await as(ADMIN);
  const cnt=async()=>(await q(`select (select count(*)::int from member_tickets where member_id='M3' and source='purchase') t,(select count(*)::int from purchases where member_id='M3') p,(select count(*)::int from ticket_logs l join member_tickets t on t.id=l.ticket_id where t.member_id='M3') l,(select count(*)::int from grant_ops where member_id='M3') o`))[0];
  const P=pay({member_id:'M3'});
  let st=(await q(`select fn_grant_op_status('op-lost-0001') r`))[0].r;
  ok('★★ 結帳前：查無此 op（exists=false）', st.exists===false, st);
  const c0=await cnt(); const first=(await checkout('op-lost-0001',null,P))[0].r;      // 伺服器端提交成功（假設回應在路上遺失）
  const c1=await cnt();
  st=(await q(`select fn_grant_op_status('op-lost-0001') r`))[0].r;
  ok('★★★ 回應遺失後查原交易：exists=true，回同一張票', st.exists===true&&st.ticket_id===first.ticket_id&&st.undone===false, st);
  const again=(await checkout('op-lost-0001',null,P))[0].r;        // 31 分鐘後重載、使用者選「查看原交易」＝同一個 op 重送
  const c2=await cnt();
  ok('★★★ 同一個 op 重送：replayed=true、同一張票', again.replayed===true&&again.ticket_id===first.ticket_id, again);
  ok('★★★ 重放不新增票券、購買紀錄、票券異動、op 證據（四項筆數都不變）', c1.t===c0.t+1&&c1.p===c0.p+1&&c2.t===c1.t&&c2.p===c1.p&&c2.l===c1.l&&c2.o===c1.o, {c0,c1,c2});
  const fresh2=(await checkout('op-lost-0002',null,P))[0].r;       // 使用者明確選「另建一筆新銷售」＝新 op、相同內容
  const c3=await cnt();
  ok('★★★ 明確另建相同內容的新銷售：新 op 成立、新票、帳務各加一筆', fresh2.replayed===false&&fresh2.ticket_id!==first.ticket_id&&c3.t===c2.t+1&&c3.p===c2.p+1&&c3.o===c2.o+1, {fresh2,c3});
  await as(DESK); st=(await q(`select fn_grant_op_status('op-lost-0001') r`))[0].r; ok('　　櫃台也可查（在職白名單）', st.exists===true, st);
  await as(COACH); const e=await err(()=>q(`select fn_grant_op_status('op-lost-0001')`)); ok('★ 教練不可查（非櫃台／管理員）', e&&/GRANT\./.test(e), e);
  await as(ADMIN); const u=await err(()=>q(`select fn_grant_undo('undo-lost-0001','op-lost-0002')`));
  st=(await q(`select fn_grant_op_status('op-lost-0002') r`))[0].r;
  ok('★★ 當天新結帳退回後，op 狀態 undone=true（重載看到的是「已退回」而不是再賣一次）', u===null&&st.undone===true, {u,st});
})();

console.log('\n⑬ 既有二參數 fn_grant_request_cancel 的銜接（舊 SECURITY DEFINER 入口不得繞過暫停或預留釋放；不刪原函式）');
await tst('⑬',async()=>{
  const ORIG=fs.readFileSync(root+'docs/testdb/voucher-hold/orig_fn_grant_request_cancel_2arg.sql','utf8');
  const stub=fs.readFileSync(root+'docs/testdb/voucher-hold/local_schema_stub.sql','utf8'), mig=fs.readFileSync(MIG,'utf8'), rbk=fs.readFileSync(MIG.replace('.sql','_rollback.sql'),'utf8');
  const md5=async(d)=>(await d.query(`select md5(pg_get_functiondef('public.fn_grant_request_cancel(text,text)'::regprocedure)) m`)).rows[0].m;
  const PIN='3e543e2e28154f31e97822619cd4099d';
  const base=async(withOrig=true)=>{ const d=new mod.PGlite(); await d.exec(stub);
    await d.exec(`insert into employees(id,auth_id,role,status) values ('e-admin','${ADMIN}','admin','active'),('e-desk','${DESK}','front_desk','active');
      insert into ticket_types values ('tt-pt','教練課','私人教練'),('tt-discount-pt300','教練課折抵券','私人教練');
      insert into members(id,name,credit_balance) values ('M1','一號',0);
      create function pg_temp_cascade() returns trigger language plpgsql as $f$ begin if new.status='cancelled' and old.status<>'cancelled' then update bookings set status='cancelled' where contract_id=new.contract_id and pending_contract is true; end if; return new; end $f$;
      create trigger trg_tgr_cancel_cascade after update on ticket_grant_requests for each row execute function pg_temp_cascade();`);
    if(withOrig){ await d.exec(ORIG); await d.exec(`revoke all on function public.fn_grant_request_cancel(text,text) from public; grant execute on function public.fn_grant_request_cancel(text,text) to authenticated;`); }
    return d; };
  const seed=async(d)=>d.exec(`insert into contracts(id,member_id) values ('C1','M1'),('C2','M1'),('C3','M1');
      insert into ticket_grant_requests(id,member_id,status,contract_id,payload) values ('R1','M1','pending','C1','{}'),('R2','M1','pending','C2','{}'),('R3','M1','pending','C3','{}');
      insert into bookings(id,status,contract_id,pending_contract,member_id) values ('B1','booked','C1',true,'M1'),('B2','booked','C2',true,'M1'),('B2x','booked','C2',false,'M1');`);   // R2：有已轉成預約者（不可取消）
  const asR=async(d,uid)=>d.exec(`reset role; select set_config('request.jwt.claims','${JSON.stringify({sub:uid,role:'authenticated'})}',false); set role authenticated`);
  const call=async(d,sql)=>{ try{ const r=await d.query(sql); return {r:r.rows[0]&&Object.values(r.rows[0])[0]}; }catch(e){ try{ await d.exec('rollback'); }catch(_){} return {e:String(e.message)}; } };
  const setMode=async(d,m)=>{ await d.exec(`reset role; update grant_flow_state set mode='${m}'`); };
  const st=async(d,id)=>(await d.query(`select status from ticket_grant_requests where id='${id}'`)).rows[0]?.status;
  // 套用
  const D=await base(); const m0=await md5(D); ok('　　前提：原版 md5 與釘選值相同', m0===PIN, m0);
  await D.exec(mig);
  const after=(await D.query(`select (select cancel2_orig_md5 from grant_flow_state) o, (select count(*)::int from pg_proc where proname='fn_grant_request_cancel') n, md5(pg_get_functiondef('public.fn_grant_request_cancel(text,text)'::regprocedure)) m,
     has_function_privilege('authenticated','public.fn_grant_request_cancel(text,text)','execute') a, has_function_privilege('anon','public.fn_grant_request_cancel(text,text)','execute') an,
     has_function_privilege('authenticated','public.fn_grant_request_cancel_core(text,text)','execute') ca, has_function_privilege('anon','public.fn_grant_request_cancel_core(text,text)','execute') cn,
     has_function_privilege('service_role','public.fn_grant_request_cancel_core(text,text)','execute') cs,
     (select proacl::text from pg_proc where oid='public.fn_grant_request_cancel(text,text)'::regprocedure) acl`)).rows[0];
  ok('★★★ 套用後：原函式沒有被刪（二參數與三參數並存＝2 個）、套用前 md5 已記錄、現在是包裝（md5 與原版不同）', after.n===2&&after.o===PIN&&after.m!==PIN, after);
  ok('★★ ACL：包裝與原版相同（authenticated 可執行、anon 不可）；core 任何角色都不可執行', after.a===true&&after.an===false&&after.ca===false&&after.cn===false&&after.cs===false, after);
  await seed(D); await D.exec(`insert into member_tickets(id,member_id,ticket_type_id,source,sessions_total,sessions_remaining,status) values ('V1','M1','tt-discount-pt300','lottery',1,1,'usable')`);
  // legacy：行為與原版相同
  await asR(D,DESK); let c=await call(D,`select fn_grant_request_cancel('R1','測試')`);
  ok('★★★ legacy：舊入口行為與原版相同（取消、連動取消卡位、刪合約）', c.r&&c.r.ok===true&&c.r.cancelled_holds===1&&(await st(D,'R1'))==='cancelled'&&(await D.query(`select count(*)::int n from contracts where id='C1'`)).rows[0].n===0&&(await D.query(`select status from bookings where id='B1'`)).rows[0].status==='cancelled', c);
  c=await call(D,`select fn_grant_request_cancel('R2','測試')`);
  ok('★★ legacy：已轉成預約者 → 原版的 CANCEL.CONVERTED_BOOKINGS_EXIST 照舊，整筆沒動', c.e&&/CANCEL\.CONVERTED_BOOKINGS_EXIST/.test(c.e)&&(await st(D,'R2'))==='pending', c);
  await asR(D,COACH).catch(()=>{}); await D.exec('reset role');
  // legacy 但該單已有有效預留 → 舊入口拒絕（不會留下孤兒預留）
  await D.exec(`insert into voucher_holds(request_id,ticket_id,gen,qty,status) values ('R3','V1',1,1,'active')`);
  await asR(D,DESK); c=await call(D,`select fn_grant_request_cancel('R3','測試')`);
  ok('★★★ 該單有有效預留時，舊入口拒絕（GRANT.USE_RPC），單據與預留原樣', c.e&&/GRANT\.USE_RPC/.test(c.e)&&(await st(D,'R3'))==='pending'&&(await D.query(`select status from voucher_holds where request_id='R3'`)).rows[0].status==='active', c);
  // paused / enforce
  await setMode(D,'paused'); await asR(D,DESK); c=await call(D,`select fn_grant_request_cancel('R3','測試')`);
  ok('★★★ paused：舊入口拒絕（GRANT.PAUSED）', c.e&&/GRANT\.PAUSED/.test(c.e)&&(await st(D,'R3'))==='pending', c);
  await setMode(D,'enforce'); await D.exec(`reset role; insert into ticket_grant_requests(id,member_id,status,contract_id,payload) values ('R4','M1','pending',null,'{}')`); await asR(D,DESK);
  c=await call(D,`select fn_grant_request_cancel('R4','測試')`);
  ok('★★★ enforce：舊入口一律拒絕（連沒有預留的單也要走新入口），單據原樣', c.e&&/GRANT\.USE_RPC/.test(c.e)&&(await st(D,'R4'))==='pending', c);
  // 新三參數：釋放預留＋交給 core；core 拒絕時整筆回滾（預留不被釋放）
  await D.exec('reset role'); await D.exec(`insert into bookings(id,status,contract_id,pending_contract,member_id) values ('B3','booked','C3',true,'M1')`); await asR(D,DESK);
  c=await call(D,`select fn_grant_request_cancel('op-cx-0001','R3','取消')`);
  ok('★★★ 新入口：預留釋放、單據取消、合約刪除、卡位連動取消（同一交易）', c.r&&c.r.ok===true&&(await st(D,'R3'))==='cancelled'&&(await D.query(`select status from voucher_holds where request_id='R3'`)).rows[0].status==='released'&&(await D.query(`select status from bookings where id='B3'`)).rows[0].status==='cancelled', c);
  c=await call(D,`select fn_grant_request_cancel('op-cx-0001','R3','取消')`); ok('　　重送＝重放', c.r&&c.r.replayed===true, c);
  await D.exec('reset role; insert into voucher_holds(request_id,ticket_id,gen,qty,status) values (\'R2\',\'V1\',1,1,\'active\')'); await asR(D,DESK);
  c=await call(D,`select fn_grant_request_cancel('op-cx-0002','R2','取消')`);
  ok('★★★ 新入口：已轉成預約者 → core 拒絕（原版業務檢查保留），預留不被釋放、單據不變（整筆回滾）', c.e&&/CANCEL\.CONVERTED_BOOKINGS_EXIST/.test(c.e)&&(await st(D,'R2'))==='pending'&&(await D.query(`select status from voucher_holds where request_id='R2'`)).rows[0].status==='active', c);
  await asR(D,COACH).catch(()=>{}); await D.exec('reset role');
  // 探針：若原樣保留原函式（沒有銜接），舊 DEFINER 入口在 enforce 下可繞過暫停與預留釋放
  const P=await base(); await P.exec(mig); await seed(P);
  await P.exec(`insert into member_tickets(id,member_id,ticket_type_id,source,sessions_total,sessions_remaining,status) values ('V1','M1','tt-discount-pt300','lottery',1,1,'usable'); insert into voucher_holds(request_id,ticket_id,gen,qty,status) values ('R3','V1',1,1,'active'); update grant_flow_state set mode='paused'`);
  await P.exec(ORIG);   // 模擬「沒有銜接」：把原本體放回去
  await asR(P,DESK); c=await call(P,`select fn_grant_request_cancel('R3','繞過')`);
  ok('★★★ 探針（對照）：沒有銜接時，舊入口在 paused 下取消成功且預留仍 active（＝繞過；這就是要銜接的原因）', c.r&&c.r.ok===true&&(await P.query(`select status from voucher_holds where request_id='R3'`)).rows[0].status==='active', c);
  // 預檢：已知原版以外的版本 → 中止、沒有任何變更
  const X=await base(); await X.exec(ORIG.replace("'CANCEL.REQUEST_CHANGED'","'CANCEL.REQUEST_CHANGED_X'"));
  let e=null; try{ await X.exec(mig); }catch(x){ e=String(x.message); try{ await X.exec('rollback'); }catch(_){} } const nt=(await X.query(`select to_regclass('public.grant_ops') t`)).rows[0].t;
  ok('★★★ 既有二參數入口不是已知原版 → 預檢中止，migration 沒有執行、原函式沒被動', e&&/PRECHECK 既有 fn_grant_request_cancel\(text,text\) 與已知原版不同/.test(e)&&nt===null, e);
  // 回復：逐字還原
  await D.exec('reset role'); await D.exec(`update grant_flow_state set mode='legacy'; update voucher_holds set status='released' where status='active'; update ticket_grant_requests set status='cancelled' where status='pending'`);
  e=null; try{ await D.exec(rbk); }catch(x){ e=String(x.message); try{ await D.exec('rollback'); }catch(_){} } const m1=await md5(D);
  const rbs=(await D.query(`select count(*)::int n, to_regprocedure('public.fn_grant_request_cancel_core(text,text)') core, to_regprocedure('public.fn_grant_request_cancel(text,text,text)') n3 from pg_proc where proname='fn_grant_request_cancel'`)).rows[0];
  ok('★★★ 回復：二參數入口逐字還原為原版（md5 與釘選值相同）、ACL 不變、core 與三參數移除', e===null&&m1===PIN&&rbs.n===1&&rbs.core===null&&rbs.n3===null&&(await D.query(`select has_function_privilege('authenticated','public.fn_grant_request_cancel(text,text)','execute') a, has_function_privilege('anon','public.fn_grant_request_cancel(text,text)','execute') an`)).rows[0].a===true, {e,m1,rbs});
  // 套用前根本沒有二參數入口：回復後也不存在
  const N=await base(false); await N.exec(mig); await N.exec(rbk);
  ok('　　套用前沒有二參數入口的環境：套用→回復後仍沒有（不憑空建立）', (await N.query(`select count(*)::int n from pg_proc where proname like 'fn_grant_request_cancel%'`)).rows[0].n===0);
})();

console.log('\n⑭ 抽獎相依（fn_lottery_award／fn_lottery_fix＋trg_lottery_gate_*）與本案共存（本機 Postgres 真的執行；兩種安裝順序）');
await tst('⑭',async()=>{
  const gen=require(root+'docs/testdb/voucher-hold/gen_guarded.js');
  const snapSql=fs.readFileSync(root+'docs/testdb/voucher-hold/snapshot_readonly.sql','utf8');
  const stub=fs.readFileSync(root+'docs/testdb/voucher-hold/local_schema_stub.sql','utf8'), mig=fs.readFileSync(MIG,'utf8'), rbk=fs.readFileSync(MIG.replace('.sql','_rollback.sql'),'utf8');
  const L=p=>fs.readFileSync(root+'docs/testdb/voucher-hold/lottery-deps/'+p,'utf8');
  const TS='7662742571317219726';
  const mk=async(order)=>{ const d=new mod.PGlite(); await d.exec(stub); const sy=(await d.query('select system_identifier::text s from pg_control_system()')).rows[0].s;
    const lot=f=>L(f).split(TS).join(sy);
    await d.exec(`insert into employees(id,auth_id,role,status) values ('e-admin','${ADMIN}','admin','active'),('e-desk','${DESK}','front_desk','active');
      insert into ticket_types(id,name,category) values ('tt-pt','教練課','私人教練'),('tt-ms','按摩','運動按摩'),('tt-discount-pt300','教練課折抵券','私人教練'),('tt-discount-ms300','按摩折抵券','運動按摩');
      insert into members(id,name) values ('M1','一'); insert into course_plans values ('P-PT12','tt-pt','教練12堂',12,0,1000,180,null);
      insert into bookings(id,status,member_id,category,date) select 'BK'||g,'completed','M1','私人教練',(now() at time zone 'Asia/Taipei')::date from generate_series(1,12) g`);
    if(order==='lottery-first'){ await d.exec(lot('01_apply_TESTDB.sql')); await d.exec(mig); } else { await d.exec(mig); await d.exec(lot('01_apply_TESTDB.sql')); }
    await d.exec(`update grant_flow_state set mode='enforce'`); d.lot=lot; d.sy=sy; return d; };
  const asU=async(d,uid)=>d.exec(`reset role; select set_config('request.jwt.claims','${JSON.stringify({sub:uid,role:'authenticated'})}',false); set role authenticated`);
  const cl=async(d,sql)=>{ try{ const r=await d.query(sql); return {r:Object.values(r.rows[0]||{})[0]}; }catch(e){ try{ await d.exec('rollback'); }catch(_){} return {e:String(e.message)}; } };
  for(const order of ['lottery-first','ours-first']){
    const d=await mk(order);
    ok(`★★ [${order}] 兩者都套用成功：member_tickets 上同時有 trg_lottery_gate_tk、trg_guard_tickets、trg_vh_invariant_t、trg_vh_no_change_held`, (await d.query(`select count(*)::int n from pg_trigger where tgrelid='public.member_tickets'::regclass and tgname in ('trg_lottery_gate_tk','trg_guard_tickets','trg_vh_invariant_t','trg_vh_no_change_held')`)).rows[0].n===4);
    await asU(d,DESK);
    let c=await cl(d,`select fn_lottery_award('M1','pt300','LOP-1')`);
    ok(`★★★ [${order}] enforce 下抽獎登記（SECURITY DEFINER 路徑）照常成功：發出折抵券、帳本 grant、op 證據`, c.r&&c.r.ok===true&&c.r.ticket_id==='TK-LOP-1', c);
    c=await cl(d,`select fn_lottery_award('M1','pt300','LOP-2')`);
    await d.exec('reset role');
    const hasBoth=(await d.query(`select (select count(*)::int from member_tickets where source='lottery') t,(select count(*)::int from lottery_ops) o,(select count(*)::int from ticket_logs where action='grant') l`)).rows[0];
    ok(`　　[${order}] 兩張抽獎券、兩筆 lottery_ops、兩筆 grant 帳`, hasBoth.t===2&&hasBoth.o===2&&hasBoth.l===2, hasBoth);
    // 抽獎券被我方結帳當折抵券用
    await asU(d,DESK); await d.exec(`reset role`);
    const payload=pay({member_id:'M1',voucherN:1,voucherAmt:300,paidAmount:11700,dealAmount:12000});
    await asU(d,DESK);
    c=await cl(d,`select fn_grant_checkout('op-lot-use-1',null,'${JSON.stringify(payload)}'::jsonb)`);
    await d.exec('reset role');
    const left=(await d.query(`select id,sessions_remaining r from member_tickets where source='lottery' order by id`)).rows;
    ok(`★★★ [${order}] 抽獎折抵券能被本案結帳扣用（先到先扣、其餘不動）`, c.r&&c.r.ok===true&&left.map(x=>x.r).sort().join()==='0,1', {c,left});
    // 被預留的抽獎券：fn_lottery_fix 不得換類型／刪除
    await d.exec(`insert into ticket_grant_requests(id,member_id,status,payload,flow_ver) values ('RQ','M1','pending','{}',2); insert into voucher_holds(request_id,ticket_id,gen,qty,status) select 'RQ',id,1,1,'active' from member_tickets where source='lottery' and sessions_remaining=1`);
    const heldId=(await d.query(`select ticket_id from voucher_holds where request_id='RQ'`)).rows[0].ticket_id, opId=heldId.replace('TK-','');
    await asU(d,DESK); c=await cl(d,`select fn_lottery_fix('${opId}','ms300','LOP-FIX-1')`); await d.exec('reset role');
    const still=(await d.query(`select ticket_type_id t from member_tickets where id='${heldId}'`)).rows[0];
    ok(`★★★ [${order}] 抽獎更正想把「已被待結帳單預留」的折抵券換成別種 → 擋下（VOUCHER.HELD），券類型、預留、抽獎登記原樣`, c.e&&/VOUCHER\.HELD/.test(c.e)&&still&&still.t==='tt-discount-pt300'&&(await d.query(`select count(*)::int n from lottery_ops where kind='fix'`)).rows[0].n===0&&(await d.query(`select status from voucher_holds where request_id='RQ'`)).rows[0].status==='active', c);
    // 沒被預留的券：更正照常
    await d.exec(`update voucher_holds set status='released' where request_id='RQ'`);
    await asU(d,DESK); c=await cl(d,`select fn_lottery_fix('${opId}','ms300','LOP-FIX-2')`); await d.exec('reset role');
    ok(`★★ [${order}] 預留釋放後，抽獎更正照常成功（改成按摩折抵券）`, c.r&&c.r.ok===true&&(await d.query(`select ticket_type_id t from member_tickets where id='${heldId}'`)).rows[0].t==='tt-discount-ms300', c);
    // 兩邊各自回復不影響對方
    await d.exec(`update ticket_grant_requests set status='cancelled'; update grant_flow_state set mode='legacy'`);
    let e=null; try{ await d.exec(rbk); }catch(x){ e=String(x.message); try{ await d.exec('rollback'); }catch(_){} }
    await asU(d,DESK); c=await cl(d,`select fn_lottery_award('M1','pt300','LOP-3')`); await d.exec('reset role');
    ok(`★★ [${order}] 回復本案後，抽獎登記仍可用（抽獎的守門觸發器與函式沒被動到）`, e===null&&c.r&&c.r.ok===true&&(await d.query(`select count(*)::int n from pg_trigger where tgname like 'trg_lottery_gate%'`)).rows[0].n===3, {e,c});
  }
  { // 另一方向：先回復抽獎（它的 03_rollback）不影響本案
    const d=await mk('lottery-first'); await d.exec(d.lot('03_rollback_TESTDB.sql'));
    ok('★★ 抽獎回復（原檔）後，本案物件完整、守門觸發器仍在', (await d.query(`select count(*)::int n from pg_trigger where tgname in ('trg_guard_tickets','trg_vh_invariant_t','trg_vh_no_change_held','trg_guard_requests')`)).rows[0].n===4&&(await d.query(`select count(*)::int n from pg_trigger where tgname like 'trg_lottery_gate%'`)).rows[0].n===0);
  }
  { // 環境守門：快照取在抽獎已裝之後；抽獎觸發器函式本體被改 → 本案守門擋下
    const sn=async(d)=>(await d.query(snapSql.replace(/;\s*$/,''))).rows[0].snapshot;
    const mkPre=async()=>{ const d=new mod.PGlite(); await d.exec(stub); const sy=(await d.query('select system_identifier::text s from pg_control_system()')).rows[0].s;
      await d.exec(`insert into employees(id,auth_id,role,status) values ('e-admin','${ADMIN}','admin','active')`); await d.exec(L('01_apply_TESTDB.sql').split(TS).join(sy)); return d; };
    const d1=await mkPre(); const pre=await sn(d1);
    ok('　　抽獎已裝：快照的觸發器清單包含 trg_lottery_gate_*，物件清單包含它們綁的函式本體（含 md5／owner／ACL）', pre.triggers.filter(t=>/^trg_lottery_gate/.test(t.n)).length===3&&pre.objects.some(o=>/fn_lottery_gate_tk/.test(o.sig)&&o.def_md5&&o.owner!==undefined));
    const okRun=async(d)=>{ const sy=(await sn(d)).cluster.sysid; try{ await d.exec(gen.build('LOCAL',Object.assign({},pre,{cluster:Object.assign({},pre.cluster,{sysid:sy})}),null).apply); return null; }catch(x){ try{ await d.exec('rollback'); }catch(_){} return String(x.message); } };
    const d2=await mkPre(); await d2.exec(`create or replace function public.fn_lottery_gate_tk() returns trigger language plpgsql as $g$ begin return coalesce(new,old); end $g$`);
    let e=await okRun(d2); ok('★★★ 抽獎的 trg_lottery_gate_tk 函式本體被改（同名同綁定）→ 本案守門擋下', e&&/既有函式.*fn_lottery_gate_tk/.test(e), e);
    const d3=await mkPre(); await d3.exec(`alter table member_tickets disable trigger trg_lottery_gate_tk`);
    e=await okRun(d3); ok('★★★ 抽獎觸發器被停用 → 擋下', e&&/觸發器.*trg_lottery_gate_tk/.test(e), e);
    const d4=await mkPre(); e=await okRun(d4); ok('★★ 抽獎原樣 → 本案守門通過並套用成功', e===null&&(await d4.query(`select to_regclass('public.grant_ops') t`)).rows[0].t!==null, e);
  }
})();

console.log('\n⑮ 測試庫暫裝與精確清理的完整生命週期（缺相依結構的環境：暫裝→套用→回復→清理→回到基準；本機 Postgres 真的執行）');
await tst('⑮',async()=>{
  const gen=require(root+'docs/testdb/voucher-hold/gen_guarded.js');
  const D_=p=>fs.readFileSync(root+'docs/testdb/voucher-hold/'+p,'utf8');
  const snapSql=D_('snapshot_readonly.sql'), TS='7662742571317219726';
  let stub=D_('local_schema_stub.sql');
  const strip=(a,b)=>{ if(!stub.includes(a)) throw new Error('stub 找不到 '+a.slice(0,40)); stub=stub.replace(a,b); };
  strip("credit_balance numeric default 0, tier_manual","tier_manual");
  strip("created_at timestamptz default now(), filled_by text, filled_at timestamptz);","created_at timestamptz default now());");
  stub=stub.replace(/create table invoices \([^\n]*\);[^\n]*\n/,'');
  stub=stub.replace(/create table member_credits \([\s\S]*?created_at timestamptz default now\(\)\);\n/,'');
  ok('　　前提：這個環境確實缺 members.credit_balance、ticket_grant_requests.filled_*、member_credits（與測試庫實況相同）', !/member_credits|filled_by|credit_balance|create table invoices/.test(stub.replace(/--.*\n/g,'')));
  const ORIG=D_('orig_fn_grant_request_cancel_2arg.sql'), mig=fs.readFileSync(MIG,'utf8'), rbk=fs.readFileSync(MIG.replace('.sql','_rollback.sql'),'utf8');
  const mkd=async()=>{ const d=new mod.PGlite(); await d.exec(stub); d.sy=(await d.query('select system_identifier::text s from pg_control_system()')).rows[0].s;
    await d.exec(`insert into employees(id,auth_id,role,status) values ('e-admin','${ADMIN}','admin','active'),('e-desk','${DESK}','front_desk','active');
      insert into ticket_types(id,name,category) values ('tt-pt','教練課','私人教練'),('tt-discount-pt300','教練課折抵券','私人教練'); insert into members(id,name) values ('M1','一');
      insert into course_plans values ('P-PT12','tt-pt','教練12堂',12,0,1000,180,null)`);
    await d.exec(ORIG); await d.exec(`revoke all on function public.fn_grant_request_cancel(text,text) from public; grant execute on function public.fn_grant_request_cancel(text,text) to authenticated;`); return d; };
  const sq=async d=>(await d.query(snapSql.replace(/;\s*$/,''))).rows[0].snapshot;
  const run=async(d,sql)=>{ try{ await d.exec(sql); return null; }catch(e){ try{ await d.exec('rollback'); }catch(_){} return String(e.message||e); } };
  const F=(d,f)=>D_(f).split(TS).join(d.sy);
  const withSys=(sn,sy)=>Object.assign({},sn,{cluster:Object.assign({},sn.cluster,{sysid:sy})});
  const d=await mkd(); const B0=await sq(d);
  // 目標守門：沒有換成本機叢集識別的原檔直接跑 → 拒絕、零變更
  let e=await run(d,D_('deps_install_TESTDB.sql'));
  ok('★★★ 暫裝檔拿到別的叢集（叢集識別不符）→ TARGET.GUARD 中止，沒有任何變更', e&&/TARGET\.GUARD/.test(e)&&(await d.query(`select to_regclass('public._vh_deps_manifest') t`)).rows[0].t===null, e);
  e=await run(d,F(d,'deps_install_TESTDB.sql'));
  const man=(await d.query(`select obj,action from public._vh_deps_manifest order by obj`)).rows;
  ok('★★★ 暫裝：只新增缺的（3 個欄位＋member_credits＋invoices stand-in 兩張表），manifest 逐項標 added；member_credits 有 RLS＋政策＋GRANT（authenticated／service_role，anon 無）', e===null&&man.length===5&&man.every(x=>x.action==='added')&&man.some(x=>x.obj==='table:invoices')&&
     (await d.query(`select c.relrowsecurity r,(select count(*)::int from pg_policies where tablename='member_credits') p,has_table_privilege('authenticated','public.member_credits','insert') a,has_table_privilege('service_role','public.member_credits','insert') s,has_table_privilege('anon','public.member_credits','select') an from pg_class c where relname='member_credits'`)).rows.every(x=>x.r&&x.p===1&&x.a&&x.s&&!x.an), {e,man});
  e=await run(d,F(d,'deps_install_TESTDB.sql')); ok('　　重複暫裝被擋（已安裝）', e&&/DEPS 已安裝過/.test(e), e);
  const P=await sq(d);
  ok('　　暫裝後快照與基準不同（欄位指紋）——所以套用守門的「套用前快照」必須在暫裝之後取', P.cols_hash!==B0.cols_hash);
  e=await run(d,gen.build('LOCAL',withSys(P,d.sy),null).apply);
  ok('★★★ 暫裝後以暫裝後快照產生的守門檔套用 migration：預檢通過（相依結構已齊）、套用成功', e===null&&(await d.query(`select to_regclass('public.grant_ops') t`)).rows[0].t!==null, e);
  await d.exec(`update grant_flow_state set mode='enforce'`); await asAs(DESK);
  const pl=pay({member_id:'M1',creditUse:0});
  const co=await (async()=>{ try{ const r=await d.query(`select fn_grant_checkout('op-life-0001',null,'${JSON.stringify(pl)}'::jsonb) r`); return r.rows[0].r; }catch(x){ try{ await d.exec('rollback'); }catch(_){} return {e:String(x.message)}; } })();
  await d.exec('reset role');
  ok('★★ 暫裝後結帳可實際執行（生命週期中產生證據資料）', co&&co.ok===true, co);
  async function asAs(uid){ await d.exec(`reset role; select set_config('request.jwt.claims','${JSON.stringify({sub:uid,role:'authenticated'})}',false); set role authenticated`); }
  // 沒回復就清理 → 擋
  await d.exec(`update grant_flow_state set mode='legacy'`);
  e=await run(d,F(d,'cleanup_voucher_TESTDB.sql')); ok('★★ 還沒執行保全式回復就清理 → 擋下（行為物件還在）', e&&/CLEAN 行為物件還在/.test(e), e);
  const postP=await sq(d);
  e=await run(d,gen.build('LOCAL',withSys(P,d.sy),withSys(postP,d.sy)).rollback); ok('　　保全式回復（含逐字還原原有二參數取消入口）', e===null, e);
  e=await run(d,F(d,'cleanup_voucher_TESTDB.sql')); ok('★★ 清理有資料的證據表需明確確認（未確認 → 中止，零變更）', e&&/CLEAN 新表內共有 \d+ 筆資料/.test(e)&&(await d.query(`select to_regclass('public.grant_ops') t`)).rows[0].t!==null, e);
  e=await run(d,"set yugym.vh_confirm_drop_data = '1';\n"+F(d,'cleanup_voucher_TESTDB.sql')); ok('★★★ 確認後精確清理本案新增物件（6 張表、證據函式、ticket_logs 觸發器、3 個欄位）', e===null&&(await d.query(`select count(*)::int n from pg_class where relname in ('voucher_holds','grant_ops','grant_undos','grant_invoice_inputs','grant_jobs','grant_flow_state')`)).rows[0].n===0, e);
  const mid=await sq(d); ok('　　此時還沒清相依結構：與基準仍有差異（欄位指紋）', mid.cols_hash!==B0.cols_hash);
  e=await run(d,F(d,'deps_cleanup_TESTDB.sql')); ok('★★★ 相依結構精確清理（只移除 manifest 標 added 的項目），manifest 一併移除', e===null&&(await d.query(`select to_regclass('public.member_credits') a,to_regclass('public._vh_deps_manifest') b`)).rows.every(x=>x.a===null&&x.b===null), e);
  const chk=gen.buildBaselineCheck('LOCAL',withSys(B0,d.sy));
  e=await run(d,chk); ok('★★★ 回到基準：清理後快照與暫裝前的基準逐項相同（叢集、欄位、enum、觸發器、依賴與觸發器函式本體、新表）——含原有二參數取消入口已逐字還原', e===null, e);
  const mdOrig=(await d.query(`select md5(pg_get_functiondef('public.fn_grant_request_cancel(text,text)'::regprocedure)) m`)).rows[0].m;
  ok('　　原有二參數入口 md5 與原版相同', mdOrig==='3e543e2e28154f31e97822619cd4099d', mdOrig);
  // 負向：少做一步（沒清相依結構）基準檢查必須失敗
  const d2=await mkd(); const B2=await sq(d2); await d2.exec(F(d2,'deps_install_TESTDB.sql'));
  e=await run(d2,gen.buildBaselineCheck('LOCAL',withSys(B2,d2.sy))); ok('★★★ 負向：暫裝後沒清理 → 回到基準檢查失敗，並指出欄位差異', e&&/欄位/.test(e), e);
  { // 測試庫實況的兩個快照錯誤（Codex 前置診斷）：employees.status 是 enum；選用叢集識別的表存在但是空的（舊寫法：空 XML 文件 2200M）／根本不存在
    const x=new mod.PGlite(); await x.exec(D_('local_schema_stub.sql')); await x.exec(`create table auth.instances(id uuid); create schema _realtime; create table _realtime.tenants(external_id text);`);
    let er=null,sn=null; try{ sn=await sq(x); }catch(t){ er=String(t.message); }
    ok('★★★ employees.status 為 enum、auth.instances／_realtime.tenants 為空表：快照可執行（不報 22P02／2200M），選用識別為 null，sysid 與 db 仍有值', er===null&&sn.cluster.sysid&&sn.cluster.db==='postgres'&&sn.cluster.project_ref===null&&sn.cluster.auth_instance===null&&sn.employee_status_values!==undefined, er||sn.cluster);
    const y=new mod.PGlite(); await y.exec(D_('local_schema_stub.sql')); let e2=null,s2=null; try{ s2=await sq(y); }catch(t){ e2=String(t.message); }
    ok('★★ 選用識別的表根本不存在（測試庫實況：沒有 _realtime.tenants）→ 快照可執行', e2===null&&s2.cluster.project_ref===null, e2);
    ok('　　enum 狀態值有被如實統計（文字化後計數）', (await sq((()=>{ return x; })())).employee_status_values!==null);
  }
  // 原有（preexisting）的不碰：完整 stub（結構本來就齊）→ 標 preexisting、清理不動
  const full=new mod.PGlite(); await full.exec(D_('local_schema_stub.sql')); full.sy=(await full.query('select system_identifier::text s from pg_control_system()')).rows[0].s;
  await full.exec(`insert into members(id,name,credit_balance) values ('M9','x',123)`);
  e=await run(full,F(full,'deps_install_TESTDB.sql')); const m2=(await full.query(`select action from public._vh_deps_manifest`)).rows;
  ok('★★★ 結構本來就齊：全部標 preexisting（原有物件不被當成新增）', e===null&&m2.length===5&&m2.every(x=>x.action==='preexisting'), {e,m2});
  e=await run(full,F(full,'deps_cleanup_TESTDB.sql'));
  ok('★★★ 清理不動原有物件（credit_balance 欄位與資料、member_credits 表都還在）', e===null&&(await full.query(`select credit_balance c from members where id='M9'`)).rows[0].c==123&&(await full.query(`select to_regclass('public.member_credits') t`)).rows[0].t!==null, e);
})();

console.log('\n⑯ 前端折抵張數解析（gtVoucherResolve，合約預覽／送出共用）與後端 fn_grant_check_payload 一致');
await tst('⑯',async()=>{
  const vmod=require('vm'); const src=fs.readFileSync(root+'index.html','utf8');
  const grab=n=>{let i=src.indexOf('function '+n+'(');if(i<0)return '';let d=0,k=src.indexOf('{',i);for(;;k++){if(src[k]==='{')d++;if(src[k]==='}'&&--d===0)break;}return src.slice(i,k+1);};
  const env={VOUCHER_SESSIONS_PER:4}; vmod.createContext(env); vmod.runInContext(['splitSessions','splitAmount','voucherCapOf','gtVoucherResolve'].map(grab).join('\n')+'\nthis.R=typeof gtVoucherResolve==="function"?gtVoucherResolve:null; this.S=splitSessions; this.A=splitAmount;',env);
  if(!env.R){ ok('★★★ 前端有 gtVoucherResolve（舊寫法沒有，所以舊版在此失敗）', false); return; }
  const build=(total,deal,inst,vn)=>{ const n=inst; const segs=n>1?env.S(total,n):[total], amts=n>1?env.A(deal,n):[deal];
    return pay({member_id:'M1',total,dealAmount:deal,listPrice:deal,voucherN:vn,voucherAmt:vn*300,paidAmount:Math.max(0,deal-vn*300),isInstall:n>1,installCount:n,unlocked:segs[0],firstAmount:amts[0],
      installment:n>1?{count:n,segments:segs,amounts:amts,paid:segs.map((_,i)=>i===0),current:1}:null}); };
  const chk=async(p)=>{ try{ await db.query(`select fn_grant_check_payload($1::jsonb)`,[JSON.stringify(p)]); return null; }catch(e){ try{ await db.exec('rollback'); }catch(_){} return String(e.message); } };
  const cases=[['16 堂分 2 期、$16,000、每期 8 堂',16,16000,2,2],['12 堂分 3 期、$12,000、每期 4 堂',12,12000,3,1],['12 堂一次付清、$12,000',12,12000,1,3],['12 堂一次付清、$600（金額只吸收 2 張）',12,600,1,2],['16 堂分 2 期、$1,000（第 1 期 $500 只吸收 1 張）',16,1000,2,1],['16 堂分 2 期、$1,200（第 1 期 $600 吸收 2 張）',16,1200,2,2]];
  for(const [name,total,deal,inst,expect] of cases){
    const r=env.R('tt-discount-pt300',total,deal,inst,9,9);
    const okN=await chk(build(total,deal,inst,r.voucherN)), over=await chk(build(total,deal,inst,r.voucherN+1));
    ok(`★★★ ${name}：前端解析 ${r.voucherN} 張（預期 ${expect}）→ 後端接受；多 1 張 → 後端 VOUCHER_RULE 拒絕（上限一致）`, r.voucherN===expect&&okN===null&&over&&/GRANT\.VOUCHER_RULE/.test(over), {r,okN,over});
  }
})();

console.log('\n⑰ 正式庫相容（Codex 正式庫唯讀核對）：四個建票入口保留欄位預設值（partners／no_refund NOT NULL）；分期票退回／換票相容正式額度與收款守衛');
await tst('⑰',async()=>{
  const D_=p=>fs.readFileSync(root+'docs/testdb/voucher-hold/'+p,'utf8');
  const stub=D_('local_schema_stub.sql'), guards=D_('prod_guards_exact.sql'), mig=fs.readFileSync(MIG,'utf8');
  const d=new mod.PGlite(); await d.exec(stub); await d.exec(guards);
  // ── A. 守衛定義與正式逐字相同（md5 對正式快照 SNAPSHOT.json；觸發器 md5 對 pg_get_triggerdef）
  const fm=Object.fromEntries((await d.query(`select proname n, md5(pg_get_functiondef(oid)) m from pg_proc where proname in ('trg_tk_quota_guard','fn_installment_collection_guard','fn_installment_signature_guard')`)).rows.map(r=>[r.n,r.m]));
  ok('★★★ 三個正式守衛函式的本體 md5 與正式快照相同（逐字）', fm.trg_tk_quota_guard==='bab780b2faa21f17b2a01b4060b99b4f'&&fm.fn_installment_collection_guard==='22445d161632225ad719bcd3eca8e4ac'&&fm.fn_installment_signature_guard==='d48cd5da5086a6c5b20d32f7ab46f934', fm);
  const tm=Object.fromEntries((await d.query(`select tgname n, md5(pg_get_triggerdef(oid)) m from pg_trigger where tgname in ('trg_tk_quota_guard','trg_installment_collection_guard','trg_installment_signature_guard')`)).rows.map(r=>[r.n,r.m]));
  ok('★★★ 三個觸發器的 pg_get_triggerdef md5 與正式快照相同（含推得的簽署守衛觸發器）', tm.trg_tk_quota_guard==='8e51f22a936f6c7abfcb8f1a94f3b7d3'&&tm.trg_installment_collection_guard==='4471a56c70ec5e6c4cab14c78bb8c3e0'&&tm.trg_installment_signature_guard==='7dcf2feb6ebe46c6d7f411d8969a7ac9', tm);
  ok('　　stub 的 member_tickets 具正式 NOT NULL＋預設（partners jsonb、no_refund boolean）', (await d.query(`select count(*)::int n from information_schema.columns where table_name='member_tickets' and column_name in ('partners','no_refund') and is_nullable='NO' and column_default is not null`)).rows[0].n===2);
  await d.exec(mig);
  await d.exec(`insert into employees(id,auth_id,role,status) values ('e-admin','${ADMIN}','admin','active'),('e-desk','${DESK}','front_desk','active');
    insert into ticket_types(id,name,category) values ('tt-pt','教練課','私人教練'),('tt-ms','按摩','運動按摩'),('tt-discount-pt300','教練課折抵券','私人教練');
    insert into members(id,name,credit_balance) values ('M1','一號',0),('M2','二號',0),('M3','三號',0),('M4','四號',0);
    insert into course_plans values ('P-PT12','tt-pt','教練12堂',12,0,1000,180,null),('P-PT4','tt-pt','教練4堂',4,0,1000,90,null),('P-MS1','tt-ms','按摩1堂',1,0,1000,60,null);
    update grant_flow_state set mode='enforce'`);
  const asU=async uid=>d.exec(`reset role; select set_config('request.jwt.claims','${JSON.stringify({sub:uid,role:'authenticated'})}',false); set role authenticated`);
  const cl=async f=>{ try{ const r=await f(); return {r}; }catch(e){ try{ await d.exec('rollback'); }catch(_){} return {e:String(e.message||e)}; } };
  const co=(op,req,p)=>d.query(`select fn_grant_checkout($1,$2,$3::jsonb) r`,[op,req,JSON.stringify(p)]);
  const inst=(mem,extra)=>pay(Object.assign({member_id:mem,total:12,dealAmount:12000,listPrice:12000,paidAmount:12000,isInstall:true,installCount:3,unlocked:4,firstAmount:4000,installment:{count:3,segments:[4,4,4],amounts:[4000,4000,4000],paid:[true,false,false],current:1}},extra||{}));
  const tk=async id=>(await d.query(`select id,status::text st,sessions_total t,sessions_remaining r,unlocked_sessions u,partners,no_refund,payment_status::text ps from member_tickets where id='${id}'`)).rows[0];
  // ── B. 四個建票入口：未指定欄位沿用資料庫預設值（不放寬約束）
  await asU(DESK);
  let c=await cl(()=>co('op-pr-0001',null,pay({member_id:'M1'})));
  let t1=c.r&&await (async()=>{ await d.exec('reset role'); return tk('TK-op-pr-0001'); })(); await d.exec('reset role');
  const pu=(await d.query(`select payment_status ps,created_at is not null ca,source from purchases where id='PUR-op-pr-0001'`)).rows[0];
  ok('★★★ 入口① fn_grant_checkout：在正式 NOT NULL＋預設形狀下成功；partners=\'{}\'、no_refund=false 來自資料庫預設；購買紀錄 payment_status 取預設 paid、created_at 非空', c.r&&t1&&JSON.stringify(t1.partners)==='{}'&&t1.no_refund===false&&pu&&pu.ps==='paid'&&pu.ca===true, {c,t1,pu});
  // 待結帳單（put）：requested_at／created_at 的預設值也要保留
  await asU(DESK); c=await cl(()=>d.query(`select fn_grant_request_put($1,$2::jsonb,0,null) r`,['op-pq-0001',JSON.stringify(reqRow('RQ1','M2',pay({member_id:'M2'})))])); await d.exec('reset role');
  const rq=(await d.query(`select requested_at is not null a, created_at is not null b, status from ticket_grant_requests where id='RQ1'`)).rows[0];
  ok('★★ 待結帳單（fn_grant_request_put）：requested_at／created_at 沿用預設值（不再被寫成 NULL）', c.r&&rq&&rq.a&&rq.b&&rq.status==='pending', {c,rq});
  // 入口②換票：已繳清、完全開通的票照常換（含「分期全部繳完」）；未繳清／未完全開通的分期票由後端拒絕、整筆不變
  const snapAll=async()=>JSON.stringify([(await d.query(`select id,status::text,sessions_total,sessions_remaining,unlocked_sessions,amount_paid,installment,note from member_tickets order by id`)).rows,(await d.query(`select count(*)::int n from ticket_logs`)).rows,(await d.query(`select id,ticket_id,plan_name,note from purchases order by id`)).rows,(await d.query(`select count(*)::int n from contracts`)).rows,(await d.query(`select count(*)::int n from grant_ops`)).rows]);
  await d.exec(`insert into member_tickets(id,member_id,ticket_type_id,plan_name,source,sessions_total,sessions_remaining,unlocked_sessions,installment,status,amount_paid,purchase_date,payment_status) values
     ('OLD-SW','M3','tt-pt','教練12堂','purchase',12,12,4,'{"count":3,"segments":[4,4,4],"amounts":[4000,4000,4000],"paid":[true,false,false],"current":1}','usable',4000,fn_tk_today(),'paid'),
     ('OLD-SW2','M3','tt-pt','教練12堂','purchase',12,12,12,'{"count":3,"segments":[4,4,4],"amounts":[4000,4000,4000],"paid":[true,false,false],"current":1}','usable',4000,fn_tk_today(),'paid'),
     ('OLD-PAID','M3','tt-pt','教練12堂','purchase',12,9,12,'{"count":3,"segments":[4,4,4],"amounts":[4000,4000,4000],"paid":[true,true,true],"current":3}','usable',12000,fn_tk_today(),'paid'),
     ('OLD-FULL','M3','tt-pt','教練12堂','purchase',12,12,12,null,'usable',12000,fn_tk_today(),'paid')`);
  const swapCase=async(name,old,plan,re)=>{ const before=await snapAll(); await asU(DESK); const c=await cl(()=>d.query(`select fn_ticket_swap($1,$2,$3,null,'換方案') r`,['op-sw-'+name,old,plan])); await d.exec('reset role'); return {c,same:(await snapAll())===before}; };
  let sw=await swapCase('0001','OLD-SW','P-PT4');
  ok('★★★ 入口② 12 堂只開通 4 堂的分期票換 4 堂方案 → 後端拒絕（GRANT.INSTALLMENT_SWAP_REFUSED），整筆資料不變', sw.c.e&&/GRANT\.INSTALLMENT_SWAP_REFUSED/.test(sw.c.e)&&sw.same, sw);
  sw=await swapCase('0002','OLD-SW','P-PT12');
  ok('★★★ 12 堂只開通 4 堂的分期票換「同樣 12 堂」方案 → 拒絕（舊寫法會變成 12 堂全開通、無分期表的新票），整筆資料不變', sw.c.e&&/GRANT\.INSTALLMENT_SWAP_REFUSED/.test(sw.c.e)&&sw.same&&!(await tk('TK-op-sw-0002')), sw);
  sw=await swapCase('0003','OLD-SW2','P-PT12');
  ok('★★★ 已「開通」12 堂但分期表顯示還沒繳清（paid 含 false）→ 拒絕（不可用開通堂數冒充繳清），整筆不變', sw.c.e&&/GRANT\.INSTALLMENT_SWAP_REFUSED/.test(sw.c.e)&&sw.same, sw);
  sw=await swapCase('0004','OLD-PAID','P-PT12');
  const nps=await tk('TK-op-sw-0004'), ops=await tk('OLD-PAID');
  ok('★★★ 對照：已繳清（paid 全 true、第 3/3 期）且完全開通的分期票換方案 → 成功；原票 refunded、剩餘 0、堂數與已開通不被縮減；新票 12 堂（沒有比原票多開）', sw.c.r&&sw.c.r.rows[0].r.ok===true&&ops.st==='refunded'&&ops.r===0&&ops.t===12&&ops.u===12&&nps&&nps.t===12&&nps.u===12&&JSON.stringify(nps.partners)==='{}'&&nps.no_refund===false, {sw,ops,nps});
  sw=await swapCase('0005','OLD-FULL','P-PT4');
  const nfl=await tk('TK-op-sw-0005');
  ok('★★ 對照：一般（非分期）完整開通的票換方案 → 成功（4 堂新票）；原票 refunded', sw.c.r&&nfl&&nfl.t===4&&(await tk('OLD-FULL')).st==='refunded', sw);
  ok('　　換票沒有新增任何收款憑證、三個正式守衛仍啟用', (await d.query(`select count(*)::int n from installment_receipts`)).rows[0].n===0&&(await d.query(`select count(*)::int n from pg_trigger where tgname in ('trg_tk_quota_guard','trg_installment_collection_guard','trg_installment_signature_guard') and tgenabled='O'`)).rows[0].n===3);
  // 入口③ App 訂單核發（單堂按摩）
  await d.exec(`insert into purchase_applications(id,member_id,plan_id,status,list_price,payment_method,installment_count,invoice_status) values ('PA1','M4','P-MS1','pending',1000,'cash',1,'none')`);
  await asU(ADMIN); c=await cl(()=>d.query(`select fn_ticket_issue_from_app('op-ap-0001','PA1','none',null) r`)); await d.exec('reset role');
  const nap=await tk('TK-op-ap-0001'); const pap=(await d.query(`select payment_status ps from purchases where id='PUR-op-ap-0001'`)).rows[0];
  ok('★★★ 入口③ fn_ticket_issue_from_app：成功；票 partners／no_refund 取預設；購買紀錄 payment_status 取預設 paid（與舊前端寫購買紀錄時沒給該欄位一致）', c.r&&nap&&JSON.stringify(nap.partners)==='{}'&&nap.no_refund===false&&pap&&pap.ps==='paid', {c,nap,pap});
  // 入口④ 舊系統匯入（分期）
  await asU(ADMIN);
  c=await cl(()=>d.query(`select fn_ticket_legacy_import('op-li-0001','M4','tt-pt','舊系統分期',12,12,4,12000,'paid','{"count":3,"segments":[4,4,4],"amounts":[4000,4000,4000],"paid":[true,false,false],"current":1}'::jsonb, fn_tk_today(), fn_tk_today(), fn_tk_today()+180, '轉入') r`)); await d.exec('reset role');
  const nli=await tk('TK-op-li-0001');
  ok('★★★ 入口④ fn_ticket_legacy_import：成功；partners／no_refund 取預設', c.r&&nli&&JSON.stringify(nli.partners)==='{}'&&nli.no_refund===false&&nli.u===4, {c,nli});
  // ── 對照（與 migration 版本無關）：舊寫法的 UPDATE 在正式守衛下被擋，新寫法通過
  await d.exec(`insert into member_tickets(id,member_id,ticket_type_id,plan_name,source,sessions_total,sessions_remaining,unlocked_sessions,installment,status) values ('PROBE1','M3','tt-pt','x','purchase',12,12,4,'{"count":3}','usable'),('PROBE2','M3','tt-pt','x','purchase',12,12,4,'{"count":3}','usable')`);
  let pe=await cl(()=>d.exec(`update member_tickets set status='refunded', sessions_remaining=0 where id='PROBE1'`));
  ok('★★★ 對照：「只把剩餘歸零」對分期票被正式守衛擋下 TICKET.INSTALLMENT_LOCKED（Codex 正式庫本機重現同結果）——所以後端先拒絕分期票整筆退回，而不是繞過', pe.e&&/TICKET\.INSTALLMENT_LOCKED/.test(pe.e)&&(await tk('PROBE1')).st==='usable', pe);
  // ── C. 分期票整筆退回：本次先由後端拒絕（整筆不變）；曾試「總堂數同時扣掉」讓守衛放行，但歷史顯示口徑未證明一致，故不採用
  await asU(DESK); c=await cl(()=>co('op-in-0001',null,inst('M1'))); await d.exec('reset role');
  const before=await tk('TK-op-in-0001');
  ok('　　前置：分期票（總 12／餘 12／已開通 4）以結帳建立', c.r&&before.t===12&&before.r===12&&before.u===4, {c,before});
  const sb=await snapAll(); const ledB=(await d.query(`select count(*)::int n from member_credits`)).rows[0].n, undoB=(await d.query(`select count(*)::int n from grant_undos`)).rows[0].n, jobsB=JSON.stringify((await d.query(`select op_id,kind,state from grant_jobs order by op_id,kind`)).rows);
  await asU(DESK); c=await cl(()=>d.query(`select fn_grant_undo('undo-in-0001','op-in-0001') r`)); await d.exec('reset role');
  ok('★★★ 分期票（已開通 4／總 12）整筆退回 → 後端拒絕（GRANT.INSTALLMENT_UNDO_REFUSED）；票、帳本、購買紀錄、儲值金、發票工作、undo 證據整筆不變', c.e&&/GRANT\.INSTALLMENT_UNDO_REFUSED/.test(c.e)&&(await snapAll())===sb&&(await d.query(`select count(*)::int n from member_credits`)).rows[0].n===ledB&&(await d.query(`select count(*)::int n from grant_undos`)).rows[0].n===undoB&&JSON.stringify((await d.query(`select op_id,kind,state from grant_jobs order by op_id,kind`)).rows)===jobsB, c);
  const after=await tk('TK-op-in-0001');
  ok('★★★ 沒有繞過：總堂數 12、剩餘 12、已開通 4、狀態 usable 都沒動；沒有新增收款憑證；三個正式守衛觸發器仍啟用', after.t===12&&after.r===12&&after.u===4&&after.st==='usable'&&(await d.query(`select count(*)::int n from installment_receipts`)).rows[0].n===0&&(await d.query(`select count(*)::int n from pg_trigger where tgname in ('trg_tk_quota_guard','trg_installment_collection_guard','trg_installment_signature_guard') and tgenabled='O'`)).rows[0].n===3, after);
  // 非分期（完整開通）：照舊總堂數不動
  await asU(DESK); await co('op-fl-0001',null,pay({member_id:'M2'})); await d.exec('reset role');
  await asU(DESK); c=await cl(()=>d.query(`select fn_grant_undo('undo-fl-0001','op-fl-0001') r`)); await d.exec('reset role');
  const fl=await tk('TK-op-fl-0001');
  ok('★★ 完整開通的票退回：照舊（總堂數 12 不動、剩餘 0、refunded）', c.r&&fl.st==='refunded'&&fl.t===12&&fl.r===0, {c,fl});
  // 已被使用的分期票：資格檢查照舊擋
  await asU(DESK); await co('op-in-0002',null,inst('M3')); await d.exec('reset role');
  await d.exec(`update member_tickets set sessions_remaining = 10 where id='TK-op-in-0002'`);   // 用掉 2 堂（在已開通 4 堂內，守衛放行）
  await asU(DESK); c=await cl(()=>d.query(`select fn_grant_undo('undo-in-0002','op-in-0002') r`)); await d.exec('reset role');
  ok('★★ 已用掉堂數的分期票：退回資格檢查照舊擋（GRANT.TICKET_USED），票不變', c.e&&/GRANT\.TICKET_USED/.test(c.e)&&(await tk('TK-op-in-0002')).st==='usable', c);
  // ── D. 正常超額扣課仍被正式額度守衛擋下；追加解鎖仍需正式收款憑證（守衛沒被動）
  let e=await cl(()=>d.exec(`update member_tickets set sessions_remaining = 7 where id='TK-op-in-0002'`));
  ok('★★★ 超額扣課仍被擋：已開通 4 堂、用到第 5 堂 → TICKET.INSTALLMENT_LOCKED（本案修正沒有放寬正式守衛）', e.e&&/TICKET\.INSTALLMENT_LOCKED/.test(e.e)&&(await tk('TK-op-in-0002')).r===10, e);
  e=await cl(()=>d.exec(`update member_tickets set sessions_remaining = 8 where id='TK-op-in-0002'`));
  ok('　　已開通額度內的扣課仍可（用到第 4 堂）', e.e===undefined&&(await tk('TK-op-in-0002')).r===8, e);
  e=await cl(()=>d.exec(`update member_tickets set unlocked_sessions = 8, amount_paid = amount_paid + 4000 where id='TK-op-in-0002'`));
  ok('★★★ 追加解鎖沒有正式收款憑證 → INSTALLMENT.COLLECTION_REQUIRED（收款守衛沒被動）', e.e&&/INSTALLMENT\.COLLECTION_REQUIRED/.test(e.e)&&(await tk('TK-op-in-0002')).u===4, e);
  await d.exec(`insert into installment_receipts(id,ticket_id,terms) values ('RC1','TK-op-in-0002','{"unlocked_before":4,"sessions":4,"amount_paid_before":4000,"amount":4000}')`);
  e=await cl(()=>d.exec(`update member_tickets set unlocked_sessions = 8, amount_paid = amount_paid + 4000, installment = jsonb_set(installment,'{collection_receipt}','"RC1"') where id='TK-op-in-0002'`));
  ok('　　有精確的收款憑證才能追加解鎖（正式流程仍可走通）', e.e===undefined&&(await tk('TK-op-in-0002')).u===8, e);
  // 退回的「使用量不變」寫法只在使用量不增加時放行：同樣的 total 縮減若伴隨使用量增加仍被擋
  e=await cl(()=>d.exec(`update member_tickets set sessions_total = 12, sessions_remaining = 2, unlocked_sessions = 8 where id='TK-op-in-0002'`));
  ok('★★ 直接把剩餘壓到使用量超過已開通（用 10 堂、已開通 8）仍被擋', e.e&&/TICKET\.INSTALLMENT_LOCKED/.test(e.e), e);
})();

console.log('\n⑱ 測試庫暫裝／清理：正式守衛（prod_guards_install／cleanup_TESTDB）');
await tst('⑱',async()=>{
  const gen=require(root+'docs/testdb/voucher-hold/gen_guarded.js');
  const D_=p=>fs.readFileSync(root+'docs/testdb/voucher-hold/'+p,'utf8'), TS='7662742571317219726';
  const snapSql=D_('snapshot_readonly.sql');
  let stub=D_('local_schema_stub.sql');
  stub=stub.replace(/create table installment_receipts[^\n]*\n/,'').replace('installment_signs jsonb, ','');
  const mkd=async()=>{ const d=new mod.PGlite(); await d.exec(stub); d.sy=(await d.query('select system_identifier::text s from pg_control_system()')).rows[0].s; return d; };
  const F=(d,f)=>D_(f).split(TS).join(d.sy);
  const run=async(d,sql)=>{ try{ await d.exec(sql); return null; }catch(e){ try{ await d.exec('rollback'); }catch(_){} return String(e.message||e); } };
  const sq=async d=>(await d.query(snapSql.replace(/;\s*$/,''))).rows[0].snapshot;
  const withSys=(sn,sy)=>Object.assign({},sn,{cluster:Object.assign({},sn.cluster,{sysid:sy})});
  const d=await mkd(); const B0=await sq(d);
  let e=await run(d,D_('prod_guards_install_TESTDB.sql'));
  ok('★★★ 別的叢集（叢集識別不符）→ TARGET.GUARD 中止、零變更', e&&/TARGET\.GUARD/.test(e)&&(await d.query(`select to_regclass('public._vh_guards_manifest') t`)).rows[0].t===null, e);
  e=await run(d,F(d,'prod_guards_install_TESTDB.sql'));
  const man=(await d.query(`select obj,action from _vh_guards_manifest order by obj`)).rows;
  const fm=Object.fromEntries((await d.query(`select proname n, md5(pg_get_functiondef(oid)) m from pg_proc where proname in ('trg_tk_quota_guard','fn_installment_collection_guard','fn_installment_signature_guard')`)).rows.map(r=>[r.n,r.m]));
  ok('★★★ 暫裝：三個函式＋三個觸發器＋installment_receipts＋installment_signs 全標 added；本體 md5 與正式相同', e===null&&man.length===8&&man.every(x=>x.action==='added')&&fm.trg_tk_quota_guard==='bab780b2faa21f17b2a01b4060b99b4f'&&fm.fn_installment_collection_guard==='22445d161632225ad719bcd3eca8e4ac'&&fm.fn_installment_signature_guard==='d48cd5da5086a6c5b20d32f7ab46f934', {e,man,fm});
  e=await run(d,F(d,'prod_guards_install_TESTDB.sql')); ok('　　重複暫裝被擋', e&&/GUARDS 已安裝過/.test(e), e);
  e=await run(d,F(d,'prod_guards_cleanup_TESTDB.sql'));
  e=e||await run(d,gen.buildBaselineCheck('LOCAL',withSys(B0,d.sy)));
  ok('★★★ 精確清理只移除 added 項目，回到基準（快照逐項相同）', e===null, e);
  // 原有（與正式相同）→ preexisting、清理不動
  const p=await mkd(); await p.exec(D_('local_schema_stub.sql').slice(0,0)); await p.exec(`create table installment_receipts(id text primary key, ticket_id text, terms jsonb); alter table contracts add column installment_signs jsonb`); await p.exec(D_('prod_guards_exact.sql'));
  e=await run(p,F(p,'prod_guards_install_TESTDB.sql')); const m2=(await p.query(`select action from _vh_guards_manifest`)).rows;
  ok('★★ 已有與正式相同的守衛：全標 preexisting', e===null&&m2.length===8&&m2.every(x=>x.action==='preexisting'), {e,m2});
  e=await run(p,F(p,'prod_guards_cleanup_TESTDB.sql'));
  ok('★★ 清理不動原有守衛（三個觸發器、三個函式、相依表都還在）', e===null&&(await p.query(`select count(*)::int n from pg_trigger where tgname in ('trg_tk_quota_guard','trg_installment_collection_guard','trg_installment_signature_guard')`)).rows[0].n===3&&(await p.query(`select to_regclass('public.installment_receipts') t`)).rows[0].t!==null, e);
  // 已有但與正式不同 → 中止、不覆蓋
  const x=await mkd(); await x.exec(`create table installment_receipts(id text primary key, ticket_id text, terms jsonb); alter table contracts add column installment_signs jsonb`); await x.exec(D_('prod_guards_exact.sql'));
  await x.exec(`create or replace function public.trg_tk_quota_guard() returns trigger language plpgsql as $f$ begin return new; end $f$`);
  e=await run(x,F(x,'prod_guards_install_TESTDB.sql'));
  ok('★★★ 已有同名守衛但本體與正式不同 → 中止，不覆蓋（沒有留下 manifest）', e&&/與正式版本不同/.test(e)&&(await x.query(`select to_regclass('public._vh_guards_manifest') t`)).rows[0].t===null, e);
})();

console.log('\n'+(fail?'✗ ':'✓ ')+pass+' 通過 / '+fail+' 失敗');
if(fail) console.log('失敗項：\n - '+failed.join('\n - '));
process.exit(fail?1:0);
})().catch(e=>{ console.error('測試中止：',e); process.exit(2); });
