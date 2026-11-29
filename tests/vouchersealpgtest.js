/* 合約內容封存（P1-01A／B，階段二）：本機 PGlite 真的執行 migration（20261128 → 20261202；20261201 為開發中間版本，已被 20261202 取代，不在發布路徑），驗證：
   · 合約內容＋簽署快照＋簽署狀態同一個交易（金額／堂數／本文不一致、故障注入、失敗後直接結帳）
   · 會員電子簽：只能簽 remote、版本不符拒絕（CONTRACT.STALE）、與櫃台整列回寫的 lost-update、與取消簽署的先後
   · 已簽署／已送簽合約的關鍵欄位不可被直接修改；簽名不可由前端直接寫入
   · 發布相容：舊前端（三參數 set_sign＋整列 dbPut）搭配新 migration；新前端搭配回復後的 SQL
   STAGE=1：只套 20261128（已發布版本）→ 預期標 ★ 的測例失敗（＝缺陷證據）；STAGE=2（預設）：全套 → 全部通過。
   ⚠ pglite 為單連線：並行以「依序交錯＋同一把列鎖語意」驗證；真並行見測試庫雙連線結果（TESTDB_ROUND3_RESULTS）。結構為 local_schema_stub.sql 最小結構＋contracts 補欄位。 */
const fs=require('fs'), path=require('path');
const root=(process.env.INDEX_PATH?path.dirname(process.env.INDEX_PATH):path.join(__dirname,'..'))+'/';
const PG=process.env.PGLITE_DIR||'/tmp/pgl'; const STAGE=process.env.STAGE==='1'?1:2;
let mod; try{ mod=require(PG+'/node_modules/@electric-sql/pglite'); }catch(e){}
if(!mod){ console.log('未執行：找不到 pglite'); process.exit(0); }
let pass=0,fail=0; const failed=[];
const ok=(n,c,x)=>{ if(c){pass++;console.log('  ✓ '+n);} else {fail++;failed.push(n);console.log('  ✗ '+n+(x!==undefined?'  → '+JSON.stringify(x):''));} };
const rd=f=>fs.readFileSync(root+f,'utf8');
const MEMBER_ORIG_MD5='8d4b02dc2ad436ddc67bd092afe444be';
const ADMIN='11111111-1111-1111-1111-111111111111', MUID='22222222-2222-2222-2222-222222222222';
const SIG='data:image/png;base64,'+'A'.repeat(300);
async function build(upTo){
  const db=new mod.PGlite();
  await db.exec(rd('docs/testdb/voucher-hold/local_schema_stub.sql'));
  await db.exec(`alter table contracts add column body_snapshot text, add column fill_snapshot text;
    alter table contracts alter column sign_type set default 'paper', alter column sign_type set not null, alter column signed_at set default now();   -- 與正式庫／測試庫一致：省略欄位＝紙本＋現在簽回（舊問題的根源）
    create or replace function current_member_id() returns text language sql stable security definer set search_path to 'public','pg_temp' as $f$
      select nullif(nullif(current_setting('request.jwt.claims', true), '')::json->>'mid','') $f$;`);
  // 正式庫原本的 fn_member_sign_contract（逐字取自正式庫唯讀查詢；md5 於下方核對）
  await db.exec(rd('docs/migrations/20261202_voucher_contract_seal_rollback.sql').match(/create or replace function public\.fn_member_sign_contract\(p_contract_id text, p_signature text\)[\s\S]*?END \$function\$;/)[0]);
  await db.exec(rd('docs/migrations/20261128_voucher_hold_checkout.sql'));
  if(upTo>=2) await db.exec(rd('docs/migrations/20261202_voucher_contract_seal.sql'));
  await db.exec(`insert into employees(id,auth_id,role,status) values ('e-admin','${ADMIN}','admin','active');
   insert into ticket_types values ('tt-pt','教練課','私人教練'),('tt-discount-pt300','教練課折抵券','私人教練');
   insert into members(id,name,phone,credit_balance) values ('M1','一號','0900000001',0),('M2','二號','0900000002',0);
   update grant_flow_state set mode='enforce' where id=1;`);
  return db;
}
const mk=db=>{
  const q=async(s,p)=>(await db.query(s,p)).rows;
  const err=async f=>{ try{ await f(); return null; }catch(e){ try{ await db.exec('rollback'); }catch(_){} try{ await db.exec('reset role'); }catch(_){} return String(e.message||e); } };
  const asDesk=async()=>db.exec(`reset role; select set_config('request.jwt.claims','${JSON.stringify({sub:ADMIN,role:'authenticated'})}',false)`);
  const asMember=async(mid)=>db.exec(`reset role; select set_config('request.jwt.claims','${JSON.stringify({sub:MUID,role:'authenticated',mid})}',false); set role authenticated`);
  const direct=async(sql,p)=>{ await asDesk(); await db.exec('set role authenticated'); try{ return await db.query(sql,p); } finally { await db.exec('reset role'); } };
  const pay=(mem)=>({member_id:mem,plan:{ticket_type_id:'tt-pt',name:'教練12堂',valid_days:180,category:'私人教練'},total:12,unitPrice:1000,listPrice:12000,dealAmount:12000,paidAmount:12000,voucherN:0,voucherAmt:0,method:'cash',isInstall:false,unlocked:12,installment:null,installCount:1,creditUse:0,payment_status:'paid',sale_kind:'new',sold_by:'c1',note:'',firstAmount:12000});
  let n=0;
  const mkReq=async(mem='M1',o={})=>{ n++; const id='R'+n, cid='C'+n; const p=pay(mem);
    await db.query(`insert into contracts(id,member_id,plan_name,sessions,amount,body_snapshot,fill_snapshot,signed_at,sign_type) values ($1,$2,'教練12堂',$3,$4,'BODY-v1','FILL-v1',null,'undecided')`,[cid,mem,o.sessions??12,o.amount??12000]);
    await asDesk(); await db.query(`select fn_grant_request_put($1,$2::jsonb,0,null)`,['op-seal-'+n+'-00',JSON.stringify({id,member_id:mem,member_name:'x',plan_name:'p',sessions:12,amount:12000,payload:p,contract_id:cid,sign_type:'undecided',requested_by:'t'})]);
    return {id,cid,p,mem}; };
  const C=async cid=>(await q(`select sign_type,signed_at,signature,body_snapshot,fill_snapshot,amount,sessions,note,coalesce((to_jsonb(contracts)->>'content_rev')::int,0) rev from contracts where id=$1`,[cid]))[0];
  const Rq=async id=>(await q(`select sign_type,signed_snapshot is not null snap,note from ticket_grant_requests where id=$1`,[id]))[0];
  const signSet=async(id,k,o={})=>{ await asDesk(); return q(`select fn_grant_request_sign_set($1,$2,'rnote',$3,$4,$5,$6,$7) r`,[id,k,o.cn===undefined?'cn':o.cn,o.body===undefined?'BODY-v2':o.body,o.fill===undefined?'FILL-v2':o.fill,o.amount===undefined?12000:o.amount,o.sessions===undefined?12:o.sessions]); };
  const old3=async(id,k)=>{ await asDesk(); return q(`select fn_grant_request_set_sign($1,$2,'note')`,[id,k]); };
  const memSign=async(mem,cid,rev,arity3=true)=>{ await asMember(mem); try{ const r=arity3?await q(`select fn_member_sign_contract($1,$2,$3) r`,[cid,SIG,rev]):await q(`select fn_member_sign_contract($1,$2) r`,[cid,SIG]); return r[0].r; } finally { await db.exec('reset role'); } };
  const checkout=async(id,p,op)=>{ await asDesk(); return q(`select fn_grant_checkout($1,$2,$3::jsonb) r`,[op,id,JSON.stringify(p)]); };
  return {q,err,asDesk,asMember,direct,mkReq,C,Rq,signSet,old3,memSign,checkout,pay};
};
(async()=>{
const db=await build(STAGE); const T=mk(db);
const {q,err,direct,mkReq,C,Rq,signSet,old3,memSign,checkout}=T;
console.log('階段 STAGE='+STAGE+'（1＝只有已發布的 20261128，★＝要修的缺陷；2＝20261128＋最終 20261202）');
ok('前置：正式庫原版 fn_member_sign_contract 本機重現的本體 md5 與正式庫相同', (await q(`select md5(prosrc) m from pg_proc where oid=to_regprocedure('public.fn_member_sign_contract(text,text)')`))[0].m===MEMBER_ORIG_MD5 || STAGE===2);

console.log('\n── A. 原子性：內容＋快照＋狀態同一個交易 ──');
if(STAGE===2){
 { const r=await mkReq(); const o=await signSet(r.id,'paper',{body:'BODY-NEW',fill:'FILL-NEW'});
   const c=await C(r.cid), s=await Rq(r.id);
   ok('★ 紙本：一次呼叫後，合約本文／填寫快照／金額／堂數、簽署狀態、單據快照全部到位', c.body_snapshot==='BODY-NEW'&&c.fill_snapshot==='FILL-NEW'&&c.sign_type==='paper'&&c.signed_at&&Number(c.amount)===12000&&c.sessions===12&&s.sign_type==='paper'&&s.snap&&/cn/.test(c.note), [c,s]);
   ok('　　合約內容版本 content_rev 隨內容變動 +1', c.rev===1, c.rev);
   ok('　　此時結帳可進行（合約已簽回、金額與堂數一致）', !(await err(()=>checkout(r.id,r.p,'op-seal-co-0001')))); }
 { const r=await mkReq(); const before=await C(r.cid);
   const e=await err(()=>signSet(r.id,'remote',{sessions:8}));
   const c=await C(r.cid), s=await Rq(r.id);
   ok('★ 金額相同但堂數不同：GRANT.CONTRACT_MISMATCH，單據與合約完全沒有變更', e&&/GRANT\.CONTRACT_MISMATCH/.test(e)&&s.sign_type==='undecided'&&!s.snap&&c.sign_type==='undecided'&&c.body_snapshot==='BODY-v1'&&c.rev===before.rev, [e,s,c]);
   const e2=await err(()=>signSet(r.id,'remote',{amount:11000}));
   ok('　　金額不同：同樣拒絕且無變更', e2&&/GRANT\.CONTRACT_MISMATCH/.test(e2));
   const e3=await err(()=>signSet(r.id,'remote',{body:'  '}));
   ok('　　缺合約本文：GRANT.CONTRACT_CONTENT_REQUIRED，無變更', e3&&/CONTENT_REQUIRED/.test(e3)&&(await Rq(r.id)).sign_type==='undecided'); }
 { // 故障注入：合約更新失敗 → 單據更新一併回滾（單一交易）；失敗後（模擬使用者忽略提示／重新載入）直接結帳也不會通過
   const r=await mkReq();
   await db.exec(`create function zz_fail() returns trigger language plpgsql as $f$ begin if new.sign_type='remote' then raise exception 'ZZ 注入失敗'; end if; return new; end $f$;
     create trigger zz_fail before update on contracts for each row execute function zz_fail();`);
   const e=await err(()=>signSet(r.id,'remote'));
   await db.exec('drop trigger zz_fail on contracts; drop function zz_fail()');
   const s=await Rq(r.id), c=await C(r.cid);
   ok('★ 故障注入（合約寫入失敗）：整個 RPC 回滾，單據仍是 undecided、無快照、合約不變', e&&/ZZ/.test(e)&&s.sign_type==='undecided'&&!s.snap&&c.sign_type==='undecided'&&c.body_snapshot==='BODY-v1', [e,s,c]);
   const e2=await err(()=>checkout(r.id,r.p,'op-seal-co-0002'));
   ok('★ 失敗後直接結帳：GRANT.NOT_SIGNED（沒有「半套已簽」的狀態可以被放行）', e2&&/GRANT\.NOT_SIGNED/.test(e2), e2); }
} else console.log('  （階段一沒有 fn_grant_request_sign_set；本區為階段二專屬）');

console.log('\n── B. 金額相同、堂數不同的既有合約（結帳核對）──');
{ const r=await mkReq('M1',{sessions:8});            // 合約 8 堂、單據 12 堂、金額都是 12000
  await db.query(`update contracts set sign_type='paper', signed_at=now() where id=$1`,[r.cid]);   // 以擁有者身分模擬舊流程已簽回
  const e=await err(()=>checkout(r.id,r.p,'op-seal-co-0003'));
  ok(STAGE===2?'★ 合約 8 堂／單據 12 堂、金額相同：結帳 GRANT.CONTRACT_DRIFT':'【缺陷重現】階段一：合約 8 堂／單據 12 堂、金額相同，結帳被放行（沒有錯誤）', STAGE===2?(e&&/GRANT\.CONTRACT_DRIFT/.test(e)):!e, e); }

console.log('\n── C. 電子簽：只能簽 remote、版本檢查 ──');
{ const r=await mkReq('M1');
  const a=await memSign('M1',r.cid,null,false), b=STAGE===2?await memSign('M1',r.cid,0,true):null;
  if(STAGE===2) ok('★ 未送電子簽（undecided）時，會員簽名被拒（二參數舊呼叫與三參數都一樣）：CONTRACT.NOT_REMOTE', a.error_code==='CONTRACT.NOT_REMOTE'&&b.error_code==='CONTRACT.NOT_REMOTE', [a,b]);
}
if(STAGE===2){
 { const r=await mkReq('M1'); await signSet(r.id,'remote'); const c0=await C(r.cid);
   const m2=await memSign('M2',r.cid,c0.rev);
   ok('別的會員不能簽：AUTH.FORBIDDEN', m2.error_code==='AUTH.FORBIDDEN', m2);
   const bad=await memSign('M1',r.cid,c0.rev+5);
   ok('★ 畫面版本不符（p_rev 不等於目前 content_rev）：CONTRACT.STALE，沒有寫入', bad.error_code==='CONTRACT.STALE'&&!(await C(r.cid)).signature, bad);
   const good=await memSign('M1',r.cid,c0.rev);
   const c1=await C(r.cid);
   ok('版本相符：簽署成功，寫入 signature 與 signed_at；內容未變', good.ok===true&&c1.signature&&c1.signed_at&&c1.body_snapshot==='BODY-v2', [good,c1]);
   const again=await memSign('M1',r.cid,c0.rev);
   ok('重送簽名是冪等（already）', again.ok===true&&again.already===true);
   ok('　　簽回後結帳可進行', !(await err(()=>checkout(r.id,r.p,'op-seal-co-0004')))); }
 { // 電子簽「送出後、會員簽名前」櫃台改內容：必須先取消簽署（內容被封存），重新送簽後 rev 變了，舊畫面簽不了
   const r=await mkReq('M1'); await signSet(r.id,'remote'); const v1=(await C(r.cid)).rev;
   const eDirect=await err(()=>direct(`update contracts set body_snapshot='HACK' where id=$1`,[r.cid]));
   ok('★ 已送電子簽、未簽：櫃台直接改本文被拒 CONTRACT.SEALED（會員讀得到的永遠是送簽那一版）', eDirect&&/CONTRACT\.SEALED/.test(eDirect)&&(await C(r.cid)).body_snapshot==='BODY-v2', eDirect);
   await signSet(r.id,'undecided'); await signSet(r.id,'remote',{body:'BODY-v3',fill:'FILL-v3'});
   const v2=(await C(r.cid)).rev;
   const stale=await memSign('M1',r.cid,v1);
   ok('★ 取消後改內容再送簽：舊畫面（舊 rev）簽名被拒 CONTRACT.STALE；新版 rev 可簽', v2>v1&&stale.error_code==='CONTRACT.STALE'&&(await memSign('M1',r.cid,v2)).ok===true, [v1,v2,stale]); }
 { // lost-update：櫃台先讀整列、會員簽名、櫃台整列回寫
   const r=await mkReq('M1'); await signSet(r.id,'remote'); const staleRow=await C(r.cid);
   await memSign('M1',r.cid,staleRow.rev);
   const e=await err(()=>direct(`update contracts set sign_type=$2, signed_at=$3, signature=$4, body_snapshot=$5, fill_snapshot=$6, amount=$7, sessions=$8, note=$9 where id=$1`,
       [r.cid,staleRow.sign_type,staleRow.signed_at,staleRow.signature,staleRow.body_snapshot,staleRow.fill_snapshot,staleRow.amount,staleRow.sessions,'櫃台舊資料回寫']));
   const after=await C(r.cid);
   ok('★★ lost-update：會員簽名後，櫃台以簽名前讀到的整列回寫（signature／signed_at 為空）→ CONTRACT.SIGNED_IMMUTABLE，簽名完好', e&&/CONTRACT\.SIGNED_IMMUTABLE/.test(e)&&after.signature&&after.signed_at, [e,after.signature&&'有簽名']); }
 { // 取消簽署與會員簽名的先後（單連線以兩種順序驗證；真並行見測試庫）
   const r1=await mkReq('M1'); await signSet(r1.id,'remote'); const rev=(await C(r1.cid)).rev;
   await memSign('M1',r1.cid,rev);
   const e1=await err(()=>signSet(r1.id,'undecided'));
   ok('★ 順序一（會員先簽）：取消簽署被拒 GRANT.SIGNED_LOCKED，簽名保留', e1&&/GRANT\.SIGNED_LOCKED/.test(e1)&&(await C(r1.cid)).signature);
   const r2=await mkReq('M1'); await signSet(r2.id,'remote'); const rev2=(await C(r2.cid)).rev;
   await signSet(r2.id,'undecided');
   const m=await memSign('M1',r2.cid,rev2);
   ok('★ 順序二（取消先）：會員簽名被拒 CONTRACT.NOT_REMOTE，合約維持未選', m.error_code==='CONTRACT.NOT_REMOTE'&&(await C(r2.cid)).sign_type==='undecided'&&!(await C(r2.cid)).signature, m); }
 { // 已簽署合約的關鍵條件
   const r=await mkReq('M1'); await signSet(r.id,'remote'); await memSign('M1',r.cid,(await C(r.cid)).rev);
   for(const [lbl,sql,rx] of [
     ['改本文',`update contracts set body_snapshot='X' where id=$1`,/SIGNED_IMMUTABLE/],
     ['改金額',`update contracts set amount=1 where id=$1`,/SIGNED_IMMUTABLE/],
     ['改堂數',`update contracts set sessions=1 where id=$1`,/SIGNED_IMMUTABLE/],
     ['清掉簽名',`update contracts set signature=null where id=$1`,/SIGNED_IMMUTABLE/],
     ['清掉簽回時間',`update contracts set signed_at=null where id=$1`,/SIGNED_IMMUTABLE/],
     ['改簽署方式',`update contracts set sign_type='paper' where id=$1`,/SIGNED_IMMUTABLE/],
     ['改填寫快照',`update contracts set fill_snapshot='X' where id=$1`,/SIGNED_IMMUTABLE/] ]){
     const e=await err(()=>direct(sql,[r.cid])); ok('已簽名合約：直接'+lbl+'被拒', e&&rx.test(e), e); }
   const okNote=await err(()=>direct(`update contracts set note='備註' , ticket_id='T1' where id=$1`,[r.cid]));
   ok('已簽名合約：備註／綁票（結帳會做）不受影響', !okNote, okNote);
   const e1=await err(()=>signSet(r.id,'paper')); ok('已簽（電子）後不能改成紙本：GRANT.ALREADY_SIGNED', e1&&/ALREADY_SIGNED/.test(e1));
   const before=await C(r.cid); const eEvil=await err(()=>signSet(r.id,'remote',{body:'BODY-EVIL',amount:12000}));
   const after=await C(r.cid);
   ok('會員已簽名後以不同內容重送：不是重試，GRANT.ALREADY_SIGNED（不是 UNSIGN_FIRST：已簽名連取消都不行），內容與簽名都不變', eEvil&&/GRANT\.ALREADY_SIGNED/.test(eEvil)&&after.body_snapshot===before.body_snapshot&&after.signature===before.signature&&after.rev===before.rev, eEvil);
   await signSet(r.id,'remote',{body:before.body_snapshot,fill:before.fill_snapshot,amount:Number(before.amount),sessions:before.sessions});
   const after2=await C(r.cid);
   ok('已簽（電子）後以相同內容重送：冪等，不重寫內容、不改簽名、不重複備註', after2.signature===before.signature&&after2.rev===before.rev&&after2.note===before.note); }
 { const r=await mkReq('M2'); const e=await err(()=>direct(`update contracts set signature=$2 where id=$1`,[r.cid,SIG]));
   ok('★ 櫃台不能直接把簽名寫進合約：CONTRACT.SIGNATURE_VIA_RPC', e&&/SIGNATURE_VIA_RPC/.test(e), e);
   await signSet(r.id,'paper');
   const e2=await err(()=>direct(`update contracts set body_snapshot='X' where id=$1`,[r.cid])); const e3=await err(()=>direct(`update contracts set signed_at=null where id=$1`,[r.cid]));
   ok('紙本已簽回：直接改內容（SEALED）、直接清除簽回時間（SIGN_STATE_VIA_RPC）都被拒', e2&&/SEALED/.test(e2)&&e3&&/SIGN_STATE_VIA_RPC/.test(e3), [e2,e3]);
   await signSet(r.id,'undecided'); const c=await C(r.cid);
   ok('走 RPC 取消簽署：改回 undecided＋未簽，內容可再修改', c.sign_type==='undecided'&&!c.signed_at&&!(await err(()=>direct(`update contracts set body_snapshot='OK' where id=$1`,[r.cid])))); }
}

console.log('\n── D. 發布相容：舊前端（三參數 set_sign＋整列 dbPut）搭配新 migration ──');
if(STAGE===2){
  { const r=await mkReq('M1');
    const e=await err(()=>old3(r.id,'paper')); const c=await C(r.cid), s=await Rq(r.id);
    ok('★ P1-06：舊頁面的三參數 set_sign 送紙本被伺服器拒絕 GRANT.UPGRADE_FRONTEND，單據與合約都沒有變更（不靠使用者自行更新）', e&&/GRANT\.UPGRADE_FRONTEND/.test(e)&&c.sign_type==='undecided'&&!c.signed_at&&s.sign_type==='undecided'&&!s.snap, [e,c.sign_type,s.sign_type]);
    const e2=await err(()=>old3(r.id,'remote'));
    ok('　　電子簽同樣被拒、無變更', e2&&/GRANT\.UPGRADE_FRONTEND/.test(e2)&&(await C(r.cid)).sign_type==='undecided');
    const e3=await err(()=>old3(r.id,'electronic')), s3=await Rq(r.id);
    ok('★ 舊參數值 electronic（無合法呼叫者）同樣被拒 GRANT.UPGRADE_FRONTEND：單據簽署狀態與快照、合約都不變', e3&&/GRANT\.UPGRADE_FRONTEND/.test(e3)&&s3.sign_type==='undecided'&&!s3.snap&&(await C(r.cid)).sign_type==='undecided', [e3,s3]); }
  { // 舊頁面的取消簽署（undecided）維持原行為：新流程送簽後，舊頁面仍能取消（含整列回寫備註）
    const r=await mkReq('M1'); await signSet(r.id,'remote');
    await old3(r.id,'undecided'); const c=await C(r.cid);
    ok('舊頁面取消簽署（undecided）仍可用：單據與合約同交易改回未選', c.sign_type==='undecided'&&!c.signed_at&&(await Rq(r.id)).sign_type==='undecided');
    const e=await err(()=>direct(`update contracts set sign_type='undecided', signed_at=null, note=$2, body_snapshot=$3, fill_snapshot=$4, amount=$5, sessions=$6 where id=$1`,[r.cid,'舊前端備註',c.body_snapshot,c.fill_snapshot,c.amount,c.sessions]));
    ok('　　舊頁面取消後的整列回寫（欄位值未變）不被守衛誤擋', !e, e); }
  { const r=await mkReq('M1',{sessions:8}); const e=await err(()=>old3(r.id,'paper'));
    ok('舊頁面＋內容與單據不一致：同樣 GRANT.UPGRADE_FRONTEND（不再需要比對內容，一律拒絕）', e&&/UPGRADE_FRONTEND/.test(e)); }
} else console.log('  （階段一的三參數 set_sign 仍會簽；見下方缺陷重現）');
if(STAGE===2){
  console.log('\n── D1b. 薄轉接：舊三參數 set_sign 沒有自己的規則 ──');
  { const src=(await q(`select prosrc from pg_proc where oid=to_regprocedure('public.fn_grant_request_set_sign(text,text,text)')`))[0].prosrc;
    ok('★ 單一規則來源：舊三參數函式本體只轉接 fn_grant_request_sign_set，不含任何對 contracts／ticket_grant_requests 的寫入或簽署判斷', /fn_grant_request_sign_set/.test(src)&&!/update\s+(contracts|ticket_grant_requests)/i.test(src)&&!/signed_snapshot|signature|ALREADY_SIGNED|SIGNED_LOCKED/.test(src), src.length); }
  { const r=await mkReq('M1');
    for(const k of ['remote','paper','electronic','garbage','']){ const e=await err(()=>old3(r.id,k)); ok('★ 舊三參數 p_kind='+JSON.stringify(k)+' 一律 GRANT.UPGRADE_FRONTEND 且無變更', e&&/GRANT\.UPGRADE_FRONTEND/.test(e)&&(await C(r.cid)).sign_type==='undecided'&&!(await Rq(r.id)).snap, e); }
    await signSet(r.id,'remote'); await old3(r.id,'undecided');
    ok('取消簽署經轉接：單據與合約同交易改回（由 sign_set 執行）', (await C(r.cid)).sign_type==='undecided'&&(await Rq(r.id)).sign_type==='undecided'&&!(await Rq(r.id)).snap); }
  { const r=await mkReq('M1'); await signSet(r.id,'remote'); await memSign('M1',r.cid,(await C(r.cid)).rev);
    const e=await err(()=>old3(r.id,'undecided'));
    ok('★ 會員已簽名後，經舊三參數取消簽署與直接呼叫 sign_set 結果一致：GRANT.SIGNED_LOCKED（同一條規則）', e&&/GRANT\.SIGNED_LOCKED/.test(e)&&(await C(r.cid)).signature, e); }
}
if(STAGE===2){
  console.log('\n── D3. 使用者確認的業務規則：先取消簽署才能改內容；相同內容重送冪等；不同內容不是重試 ──');
  { const r=await mkReq('M1'); await signSet(r.id,'remote'); const c0=await C(r.cid); const same={body:c0.body_snapshot,fill:c0.fill_snapshot,amount:Number(c0.amount),sessions:c0.sessions};
    await signSet(r.id,'remote',same); const c1=await C(r.cid);
    ok('★ 已送電子簽、尚未簽回：相同內容重送＝冪等（不寫任何東西、rev 與備註不變）', c1.rev===c0.rev&&c1.note===c0.note&&c1.sign_type==='remote');
    for(const [lbl,o] of [['本文',{body:'另一份本文',fill:c0.fill_snapshot,amount:Number(c0.amount),sessions:c0.sessions}],['填寫快照',{body:c0.body_snapshot,fill:'另一份',amount:Number(c0.amount),sessions:c0.sessions}],['金額',{...same,amount:1}],['堂數',{...same,sessions:1}]]){
      const e=await err(()=>signSet(r.id,'remote',o)); const c2=await C(r.cid);
      ok('★ 已送電子簽、尚未簽回：不同的'+lbl+'重送被拒 GRANT.UNSIGN_FIRST（不視為網路重試），內容與 rev 不變', e&&/GRANT\.UNSIGN_FIRST/.test(e)&&c2.rev===c0.rev&&c2.body_snapshot===c0.body_snapshot, e); }
    await signSet(r.id,'undecided'); await signSet(r.id,'remote',{body:'取消後的新本文',fill:'F9',amount:12000,sessions:12});
    const c3=await C(r.cid);
    ok('　　先取消簽署，才能改內容並重新送簽（rev +1，會員舊畫面失效）', c3.body_snapshot==='取消後的新本文'&&c3.rev>c0.rev&&c3.sign_type==='remote'); }
  { const r=await mkReq('M1'); await signSet(r.id,'remote'); const c0=await C(r.cid); const same={body:c0.body_snapshot,fill:c0.fill_snapshot,amount:Number(c0.amount),sessions:c0.sessions};
    const e=await err(()=>signSet(r.id,'paper',same)); const c1=await C(r.cid), s1=await Rq(r.id);
    ok('★ 使用者確認：已送電子簽（未簽回）改紙本，即使內容完全相同也被拒 GRANT.UNSIGN_FIRST，單據與合約都不變', e&&/GRANT\.UNSIGN_FIRST/.test(e)&&c1.sign_type==='remote'&&!c1.signed_at&&c1.rev===c0.rev&&s1.sign_type==='remote', e);
    await signSet(r.id,'undecided'); await signSet(r.id,'paper',same);
    ok('　　先取消簽署，再選紙本：可以（紙本簽回時間由資料庫寫入）', (await C(r.cid)).sign_type==='paper'&&(await C(r.cid)).signed_at!=null); }
  { const r=await mkReq('M1'); await signSet(r.id,'paper'); const c0=await C(r.cid); const same={body:c0.body_snapshot,fill:c0.fill_snapshot,amount:Number(c0.amount),sessions:c0.sessions};
    const e1=await err(()=>signSet(r.id,'remote',same));
    ok('★ 紙本已簽回改電子（內容相同）：GRANT.UNSIGN_FIRST（紙本可先取消簽署；沒有簽名圖）', e1&&/GRANT\.UNSIGN_FIRST/.test(e1)&&(await C(r.cid)).sign_type==='paper', e1);
    const e=await err(()=>signSet(r.id,'paper',{...same,body:'改過'}));
    ok('★ 紙本已簽回：以不同內容重送被拒 GRANT.UNSIGN_FIRST（原本會被靜默忽略）', e&&/GRANT\.UNSIGN_FIRST/.test(e)&&(await C(r.cid)).body_snapshot===c0.body_snapshot, e);
    await signSet(r.id,'paper',same);
    ok('　　紙本已簽回：相同內容、相同方式重送＝冪等', (await C(r.cid)).rev===c0.rev); }
  { // 會員已簽名：不能誤導成「先取消簽署」——連取消都不行，提示是 ALREADY_SIGNED
    const r=await mkReq('M1'); await signSet(r.id,'remote'); await memSign('M1',r.cid,(await C(r.cid)).rev); const c0=await C(r.cid);
    const same={body:c0.body_snapshot,fill:c0.fill_snapshot,amount:Number(c0.amount),sessions:c0.sessions};
    const eK=await err(()=>signSet(r.id,'paper',same)), eC=await err(()=>signSet(r.id,'remote',{...same,body:'改'}));
    ok('★ 會員已簽名：改簽署方式／改內容的錯誤是 GRANT.ALREADY_SIGNED（不是 UNSIGN_FIRST，不誤導成可以取消）', eK&&/GRANT\.ALREADY_SIGNED/.test(eK)&&!/UNSIGN_FIRST/.test(eK)&&eC&&/GRANT\.ALREADY_SIGNED/.test(eC)&&!/UNSIGN_FIRST/.test(eC), [eK,eC]);
    const eU=await err(()=>signSet(r.id,'undecided'));
    ok('　　取消簽署仍被拒 GRANT.SIGNED_LOCKED', eU&&/GRANT\.SIGNED_LOCKED/.test(eU));
    await signSet(r.id,'remote',same);
    ok('　　相同內容、相同方式重送＝冪等', (await C(r.cid)).signature===c0.signature&&(await C(r.cid)).rev===c0.rev); }
  console.log('\n── D4. 建立合約的資料完整性（INSERT 守衛；現場平板電子簽已廢除）──');
  { for(const [lbl,sql,rx] of [
      ['帶簽名',`insert into contracts(id,member_id,plan_name,sessions,amount,body_snapshot,signature) values ('NI1','M1','p',12,12000,'B','SIG')`,/SIGNATURE_VIA_RPC/],
      ['帶 signed_at',`insert into contracts(id,member_id,plan_name,sessions,amount,body_snapshot,signed_at) values ('NI2','M1','p',12,12000,'B',now())`,/SIGN_STATE_VIA_RPC/],
      ['sign_type=paper',`insert into contracts(id,member_id,plan_name,sessions,amount,body_snapshot,sign_type) values ('NI3','M1','p',12,12000,'B','paper')`,/SIGN_STATE_VIA_RPC/],
      ['sign_type=remote',`insert into contracts(id,member_id,plan_name,sessions,amount,body_snapshot,sign_type) values ('NI4','M1','p',12,12000,'B','remote')`,/SIGN_STATE_VIA_RPC/],
      ['sign_type=electronic（已廢除的現場平板簽）',`insert into contracts(id,member_id,plan_name,sessions,amount,body_snapshot,sign_type,signed_at,signature) values ('NI5','M1','p',12,12000,'B','electronic',now(),'SIG')`,/SIGNATURE_VIA_RPC|SIGN_STATE_VIA_RPC/] ]){
      const e=await err(()=>direct(sql)); ok('★ 櫃台直接建立合約：'+lbl+'被拒', e&&rx.test(e)&&!(await q(`select 1 from contracts where id like 'NI%'`)).length, e); }
    const eOmit=await err(()=>direct(`insert into contracts(id,member_id,plan_name,sessions,amount,body_snapshot) values ('NI7','M1','p',12,12000,'B')`));
    ok('★ 省略 sign_type／signed_at（欄位預設＝paper＋now()，舊問題根源）的建立被拒：呼叫端必須明確寫 undecided＋null', eOmit&&/SIGN_STATE_VIA_RPC/.test(eOmit), eOmit);
    const okIns=await err(()=>direct(`insert into contracts(id,member_id,plan_name,sessions,amount,body_snapshot,sign_type,signed_at,content_rev) values ('NI6','M1','p',12,12000,'B','undecided',null,7)`));
    ok('建立「未選簽署方式」的合約（現行前端的建立方式）仍可；用戶端傳入的 content_rev 一律歸 0', !okIns&&(await C('NI6')).rev===0, okIns);
    const up=await err(()=>direct(`insert into contracts(id,member_id,plan_name,sessions,amount,body_snapshot,sign_type,signed_at) values ('NI6','M1','p',12,12000,'重生本文','undecided',null) on conflict (id) do update set body_snapshot=excluded.body_snapshot`));
    ok('未送簽合約的 upsert（列印前重生的寫法）仍可', !up&&(await C('NI6')).body_snapshot==='重生本文', up);
    const r=await mkReq('M2'); await signSet(r.id,'paper');
    const up2=await err(()=>direct(`insert into contracts(id,member_id,plan_name,sessions,amount,body_snapshot,sign_type,signed_at) values ('${r.cid}','M2','p',12,12000,'偷改','undecided',null) on conflict (id) do update set body_snapshot=excluded.body_snapshot, sign_type=excluded.sign_type`));
    ok('★ 已簽回合約被 upsert（舊資料整列回寫）也被擋', up2&&/SEALED|SIGN_STATE_VIA_RPC|SIGNED_IMMUTABLE/.test(up2)&&(await C(r.cid)).sign_type==='paper', up2); }
}
console.log('\n── D2. P1-06／P1-07：會員簽名必須帶版本；簽署狀態只能走 RPC ──');
if(STAGE===2){
  { const r=await mkReq('M1'); await signSet(r.id,'remote'); const rev=(await C(r.cid)).rev;
    const a=await memSign('M1',r.cid,null,false), b=await memSign('M1',r.cid,null,true), c0=await C(r.cid);
    ok('★ P1-06：remote 合約，二參數（舊 PWA）簽名被拒 CONTRACT.REV_REQUIRED；三參數 p_rev 空值同樣被拒；沒有寫入簽名', a.error_code==='CONTRACT.REV_REQUIRED'&&b.error_code==='CONTRACT.REV_REQUIRED'&&!c0.signature&&!c0.signed_at, [a,b]);
    ok('　　帶正確版本才能簽', (await memSign('M1',r.cid,rev,true)).ok===true); }
  { const r=await mkReq('M1'); // 尚未送簽（undecided）
    for(const [lbl,sql,rx] of [
      ['直接把 sign_type 改成 paper',`update contracts set sign_type='paper' where id=$1`,/SIGN_STATE_VIA_RPC/],
      ['直接把 sign_type 改成 remote',`update contracts set sign_type='remote' where id=$1`,/SIGN_STATE_VIA_RPC/],
      ['直接寫入 signed_at（空→有值）',`update contracts set signed_at=now() where id=$1`,/SIGN_STATE_VIA_RPC/],
      ['同時改 sign_type 與 signed_at（偽造紙本已簽）',`update contracts set sign_type='paper', signed_at=now() where id=$1`,/SIGN_STATE_VIA_RPC/],
      ['直接寫入簽名',`update contracts set signature='data:image/png;base64,AAAA' where id=$1`,/SIGNATURE_VIA_RPC/] ]){
      const e=await err(()=>direct(sql,[r.cid])); ok('★ P1-07：尚未簽名的合約，'+lbl+'被拒（繞過正式 RPC 不可行）', e&&rx.test(e)&&(await C(r.cid)).sign_type==='undecided', e); }
    ok('　　尚未送簽時，內容（本文）仍可直接修改、備註可改（建立／列印重生合法流程）', !(await err(()=>direct(`update contracts set body_snapshot='新本文', note='n' where id=$1`,[r.cid])))); }
  { const r=await mkReq('M1'); await signSet(r.id,'remote');   // 已送電子簽、未簽
    const e1=await err(()=>direct(`update contracts set sign_type='paper', signed_at=now() where id=$1`,[r.cid]));
    const e2=await err(()=>direct(`update contracts set sign_type='undecided' where id=$1`,[r.cid]));
    ok('★ P1-07：已送電子簽（未簽）直接改成紙本已簽、或直接改回未選，都被拒', e1&&/SIGN_STATE_VIA_RPC/.test(e1)&&e2&&/SIGN_STATE_VIA_RPC/.test(e2)&&(await C(r.cid)).sign_type==='remote', [e1,e2]);
    ok('　　備註（不影響簽署）仍可直接改', !(await err(()=>direct(`update contracts set note='x' where id=$1`,[r.cid])))); }
  { const r=await mkReq('M1'); await signSet(r.id,'paper');   // 紙本已簽回
    const e=await err(()=>direct(`update contracts set signed_at=now()+interval '1 day' where id=$1`,[r.cid]));
    ok('★ 紙本已簽回後，連簽回時間改成另一個時間也被拒', e&&/SIGN_STATE_VIA_RPC/.test(e), e); }
  { // 合法路徑不受影響：以 SECURITY DEFINER（擁有者）身分的函式（模擬分期補簽／換票等既有 RPC）可改 contracts 的簽署相關欄位
    const r=await mkReq('M2');
    await db.exec(`create function zz_def(p text) returns void language plpgsql security definer set search_path to 'public','pg_temp' as $f$ begin update contracts set sign_type='paper', signed_at=now() where id=p; end $f$; grant execute on function zz_def(text) to authenticated`);
    const e=await err(()=>direct(`select zz_def($1)`,[r.cid]));
    ok('合法路徑：SECURITY DEFINER 函式（擁有者）仍可改簽署欄位（現行正式庫的分期補簽、換票、結帳皆為 DEFINER）', !e&&(await C(r.cid)).sign_type==='paper', e);
    await db.exec(`drop function zz_def(text)`); }
}

if(STAGE===1){
  console.log('\n── 階段一的缺陷重現（這些「發生」才算重現成功）──');
  { const r=await mkReq('M1'); const m=await memSign('M1',r.cid,undefined,false);
    ok('【缺陷重現】尚未送電子簽（undecided）合約，會員仍能簽名（fn_member_sign_contract 不檢查 sign_type）', m.ok===true, m); }
  const own=async(cid,k)=>db.query(`update contracts set sign_type=$2 where id=$1`,[cid,k]);   // 已發布前端的第二次寫入（set_sign 只改單據）
  { const r=await mkReq('M1'); await old3(r.id,'remote'); await own(r.cid,'remote'); const st=await C(r.cid);
    await memSign('M1',r.cid,undefined,false);
    const e=await err(()=>direct(`update contracts set sign_type=$2, signed_at=$3, signature=$4, note=$5 where id=$1`,[r.cid,st.sign_type,st.signed_at,st.signature,'櫃台舊資料回寫']));
    const a=await C(r.cid);
    ok('【缺陷重現】lost-update：會員簽名後，櫃台以舊資料整列回寫成功，signature／signed_at 被蓋成空值', !e&&!a.signature&&!a.signed_at, [e,a.signature,a.signed_at]); }
  { const r=await mkReq('M1'); await old3(r.id,'remote'); await own(r.cid,'remote');
    const e=await err(()=>direct(`update contracts set body_snapshot='送簽後被改的本文', sessions=8 where id=$1`,[r.cid]));
    ok('【缺陷重現】已送電子簽、尚未簽名時，櫃台可直接改本文與堂數（會員讀到的可能不是送簽那一版）', !e, e); }
  { const r=await mkReq('M1'); await old3(r.id,'remote'); await own(r.cid,'remote'); const rev=(await C(r.cid));
    const m=await memSign('M1',r.cid,undefined,false);
    ok('【缺陷重現】P1-06：階段一的二參數會員簽名不帶任何版本也能簽（舊 PWA 可簽沒讀過的新版本）', m.ok===true, m); }
  { const e=await err(()=>direct(`insert into contracts(id,member_id,plan_name,sessions,amount,body_snapshot,signed_at,sign_type,signature) values ('NI0','M1','p',12,12000,'B',now(),'paper','SIG')`));
    ok('【缺陷重現】階段一：櫃台可直接 INSERT 一份「已簽回＋簽名」的新合約（INSERT 沒有守衛）', !e&&(await C('NI0')).signature==='SIG', e); }
  { const r=await mkReq('M1'); const e=await err(()=>old3(r.id,'electronic')); const s=await Rq(r.id), c=await C(r.cid);
    ok('【行為記錄】階段一：舊三參數 electronic 會把單據改成 electronic 並鎖定簽署快照，但不同步合約（單據與合約簽署狀態分歧）', !e&&s.sign_type==='electronic'&&s.snap&&c.sign_type==='undecided', [e,s,c]); }
  { const r=await mkReq('M2'); const e=await err(()=>direct(`update contracts set sign_type='paper', signed_at=now() where id=$1`,[r.cid]));
    ok('【缺陷重現】P1-07：階段一的櫃台可直接把未送簽合約改成「紙本已簽回」（繞過簽署 RPC，單據沒有簽署快照）', !e&&(await C(r.cid)).signed_at!=null&&!(await Rq(r.id)).snap, e); }
  { const r=await mkReq('M1',{sessions:8});
    const e=await err(()=>old3(r.id,'paper')); const c=await C(r.cid);
    { const s=await Rq(r.id); ok('【缺陷重現】原版 set_sign（20261128）：只改單據並鎖快照，合約狀態與內容不同步（堂數 8≠12 照簽、交給前端第二次寫入）', !e&&s.sign_type==='paper'&&s.snap&&c.sign_type==='undecided'&&c.sessions===8, [e,s,c]); } }
}

console.log('\n── E. 回復檔（STAGE=2 時另建一份資料庫：全套→回復）──');
if(STAGE===2){
  const db2=await build(2); const T2=mk(db2);
  await db2.exec(rd('docs/migrations/20261202_voucher_contract_seal_rollback.sql'));
  const q2=T2.q;
  const md=async s=>(await q2(`select md5(prosrc) m from pg_proc where oid=to_regprocedure($1)`,[s]))[0]?.m;
  ok('回復後 fn_member_sign_contract(2 參數) 本體＝正式庫原版', (await md('public.fn_member_sign_contract(text,text)'))===MEMBER_ORIG_MD5);
  ok('回復後 fn_grant_checkout 本體＝20261128 原版', (await md('public.fn_grant_checkout(text,text,jsonb)'))==='da7f00ff8ffc46d1dfc3034517fb18cd');
  ok('回復後 fn_grant_request_set_sign 本體＝20261128 原版', (await md('public.fn_grant_request_set_sign(text,text,text)'))==='0fa62e1730a2303ce21eb89fb2f2d490');
  ok('回復後：三參數會員簽名函式、sign_set、守衛觸發器都已移除；content_rev 欄位一併移除', !(await md('public.fn_member_sign_contract(text,text,integer)'))&&!(await md('public.fn_grant_request_sign_set(text,text,text,text,text,text,numeric,integer)'))&&(await q2(`select count(*)::int c from pg_trigger where tgname='trg_contract_seal'`))[0].c===0&&(await q2(`select count(*)::int c from information_schema.columns where table_name='contracts' and column_name='content_rev'`))[0].c===0);
  const r=await T2.mkReq('M1');
  const eNew=await T2.err(()=>T2.signSet(r.id,'remote'));
  ok('新版前端搭配回復後的 SQL：呼叫 fn_grant_request_sign_set 得到「函式不存在」（明確失敗、不改任何資料；前端以 toast 顯示）', eNew&&/does not exist|不存在/.test(eNew)&&(await T2.C(r.cid)).sign_type==='undecided', eNew);
  await T2.old3(r.id,'remote'); const rq2=await T2.Rq(r.id);
  ok('回復後舊流程仍可用：三參數 set_sign（原版）可送電子簽（只改單據，合約由前端寫）', rq2.sign_type==='remote'&&rq2.snap);
  const m=await T2.memSign('M1',r.cid,undefined,false);
  ok('回復後會員二參數簽名可用（原版行為）', m.ok===true);
  const r2=await T2.mkReq('M1'); const m2=await T2.memSign('M1',r2.cid,undefined,false);
  ok('　　並回到原版行為：尚未送電子簽（undecided）也可簽——這正是階段二要修的缺陷，回復即回到原狀', m2.ok===true, m2);
  ok('回復後內容可被直接改寫（守衛已移除）', !(await T2.err(()=>T2.direct(`update contracts set body_snapshot='X' where id=$1`,[r.cid]))));
}
console.log('\n══ STAGE='+STAGE+'：'+pass+' 通過 / '+fail+' 失敗 ══'); if(fail) console.log('失敗項：\n - '+failed.join('\n - '));
process.exit(STAGE===2?(fail?1:0):0);
})().catch(e=>{ console.error('測試執行錯誤',e); process.exit(1); });
