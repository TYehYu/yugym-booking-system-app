'use strict';
/* 簽署流程的前端行為（P1-01，第二輪改為單一 RPC）：真的執行 _grantReqSetSign／_grantReqUnsign／memSignContractDo（假資料、假 RPC）。
   檢查：畫面改過的收款欄位先存進單據；簽署只打一支 fn_grant_request_sign_set（內容＋狀態同交易），任何路徑都不再整列 dbPut 合約；
   失敗時不通知、明講「都沒有更動」；會員簽名帶畫面版本（p_rev），版本過期／未送簽有明確處置。
   資料庫端的原子性、版本檢查與 lost-update 由 tests/vouchersealpgtest.js 與測試庫情境驗證。 */
const fs=require('fs'), vm=require('vm'), assert=require('assert/strict');
const src=fs.readFileSync(process.env.INDEX_PATH||require('path').join(__dirname,'../index.html'),'utf8');
function fnSrc(name){ const m=new RegExp('(?:async )?function '+name+'\\(').exec(src); assert(m,'找不到 '+name);
  let d=0,k=src.indexOf('{',m.index); for(;;k++){ if(src[k]==='{')d++; if(src[k]==='}'&&--d===0)break; } return src.slice(m.index,k+1); }
function mkEnv(o){ o=o||{};
  const log=[], toasts=[], pushes=[], modals=[]; const state={
    r:{id:'R1',status:'pending',contract_id:'C1',member_id:'M1',member_name:'測',plan_name:'方案',note:'',payload:{total:12,paidAmount:12000,dealAmount:12000,voucherN:o.voucherN||0,isInstall:false}},
    c:{id:'C1',sign_type:o.ctype||'undecided',signed_at:o.csigned||null,signature:o.sig||null,created_at:'2026-01-01',body_snapshot:'stored-b',fill_snapshot:'stored-f',amount:12000,sessions:12} };
  const env={ window:{_grVoucherTt:o.noTt?null:'tt-discount-pt300'}, console:{error(){},log(){}}, SESSION:{id:'E1',name:'櫃'},
    isDeskLike:()=>true, nowHM:()=>'10:00', confirm:()=>true, setTimeout, JSON, Number, Math, Date, Promise,
    showToast:(m)=>toasts.push(String(m)), dbCacheClear(){}, showModal:(h)=>modals.push(String(h)), closeModal(){}, ppRefreshIfOpen:async()=>true, navTo(){}, CUR_PAGE:'x',
    dbGet:async(t,id)=>JSON.parse(JSON.stringify(t==='ticket_grant_requests'?state.r:t==='contracts'?state.c:{id})),
    document:{getElementById:id=>id==='gr-amt'?{}:null},
    grFillApply:(p)=>o.same?JSON.parse(JSON.stringify(p)):Object.assign({},p,{paidAmount:9000,dealAmount:9000}),
    ctRebuildSnapshot:async()=>({body:'b',fill:'f'}), grCtAmount:p=>Number(p.paidAmount)||0, gopNewOp:()=>'OP1',
    grReqRow:r=>({id:r.id,payload:r.payload,amount:r.amount,note:r.note}),
    grpc:async(n,a)=>{ log.push(['rpc',n,a]); if(o.failRpc===n){ const er=new Error('RPC失敗:'+n); if(o.failCode) er.code=o.failCode; throw er; } return {ok:true}; },
    dbPut:async(t,x)=>{ log.push(['dbPut',t,JSON.parse(JSON.stringify(x))]); if(o.failPut===t) throw new Error('寫入失敗:'+t); },
    pushNotification:async()=>{ pushes.push(1); }, openGrantApprove:(id)=>log.push(['open',id]) };
  vm.createContext(env); vm.runInContext(['_grantReqSetSign','_grantReqUnsign','grUnsignFirstModal','_grantReqSaveFill'].map(fnSrc).join('\n')+'\nthis.S=_grantReqSetSign; this.U=_grantReqUnsign; this.F=_grantReqSaveFill;',env);
  return {env,log,toasts,pushes,state,modals};
}
let n=0; const T=async(l,f)=>{ await f(); n++; console.log('✓ '+l); };
const names=l=>l.map(x=>x[0]+':'+(x[1]||'')).join(' → ');
function memEnv(o){ o=o||{}; const calls=[], toasts=[], acts=[];
  const env={ window:{_signInk:true,_memSignRev:o.rev===undefined?{id:'C1',rev:3}:o.rev}, document:{getElementById:()=>({toDataURL:()=>'data:image/png;base64,AAAA'})},
    sb:{rpc:async(n,a)=>{ calls.push([n,a]); return {data:o.resp||{ok:true},error:null}; }},
    showToast:m=>toasts.push(String(m)), dbCacheClear(){}, closeContractReader:()=>acts.push('closeReader'), closeModal(){}, navTo:()=>acts.push('nav'), CUR_PAGE:'x',
    dbGetAll:async()=>[], SESSION:{id:'M1'}, console:{error(){},log(){}}, instSignFind(){return null}, Number, JSON, Promise };
  vm.createContext(env); vm.runInContext(fnSrc('memSignContractDo')+'\nthis.D=memSignContractDo;',env); return {env,calls,toasts,acts}; }
(async()=>{
  await T('畫面改過收款欄位：先 fn_grant_request_put（存新數字）→ 單一 fn_grant_request_sign_set（內容＋狀態同交易）；全程不整列寫合約',async()=>{
    const e=mkEnv(); await e.env.S('R1','paper');
    assert.equal(names(e.log),'rpc:fn_grant_request_put → rpc:fn_grant_request_sign_set → open:R1');
    const a=e.log[1][2]; assert.equal(a.p_request,'R1'); assert.equal(a.p_kind,'paper'); assert.equal(a.p_body,'b'); assert.equal(a.p_fill,'f'); assert.equal(a.p_amount,9000); assert.equal(a.p_sessions,12);
    assert(/簽署方式設為紙本/.test(a.p_contract_note)); assert(!e.log.some(x=>x[0]==='dbPut')); assert(!e.toasts.some(t=>/失敗|沒有設定成功/.test(t))); });
  await T('沒有改過欄位：不多打 put（只有 sign_set）',async()=>{
    const e=mkEnv({same:true}); await e.env.S('R1','paper'); assert.equal(names(e.log),'rpc:fn_grant_request_sign_set → open:R1'); });
  await T('存單據失敗：什麼都不簽（沒有 sign_set、沒有通知），並明講「尚未存起來」',async()=>{
    const e=mkEnv({failRpc:'fn_grant_request_put'}); await e.env.S('R1','remote');
    assert.equal(names(e.log),'rpc:fn_grant_request_put'); assert(e.toasts.some(t=>t.includes('尚未存起來'))); assert.equal(e.pushes.length,0); });
  await T('用券單改了欄位卻讀不到折抵券種類：在任何寫入之前就停',async()=>{
    const e=mkEnv({voucherN:1,noTt:true}); await e.env.S('R1','paper'); assert.equal(e.log.length,0); assert(e.toasts.some(t=>t.includes('折抵券種類'))); });
  await T('★ sign_set 失敗（含資料庫拒絕內容不符）：不通知、明講「都沒有更動」、重新載入畫面；沒有任何第二次寫入可失敗',async()=>{
    const e=mkEnv({same:true,failRpc:'fn_grant_request_sign_set'}); await e.env.S('R1','remote');
    assert.equal(names(e.log),'rpc:fn_grant_request_sign_set → open:R1'); assert.equal(e.pushes.length,0);
    assert(e.toasts.some(t=>t.includes('沒有設定成功')&&t.includes('都沒有更動'))); assert(!e.toasts.some(t=>/已設為電子簽/.test(t))); });
  await T('★ 在這個函式的任何路徑上都不再呼叫 dbPut(\'contracts\')（原始碼靜態檢查：避免整列回寫蓋掉會員簽名）',async()=>{
    for(const f of ['_grantReqSetSign','_grantReqUnsign']) assert(!/dbPut\(\s*['"]contracts['"]/.test(fnSrc(f)),f+' 仍有 dbPut contracts'); });
  await T('電子簽全部成功：才推播給會員（一次）',async()=>{
    const e=mkEnv({same:true}); await e.env.S('R1','remote'); assert.equal(e.pushes.length,1); assert.equal(e.log[0][2].p_kind,'remote'); });
  await T('紙本不推播',async()=>{ const e=mkEnv({same:true}); await e.env.S('R1','paper'); assert.equal(e.pushes.length,0); });
  await T('取消簽署：單一 sign_set（undecided，帶合約備註、內容欄位為空）；不寫合約；告知已改回',async()=>{
    const e=mkEnv({ctype:'paper',csigned:'2026-11-01T00:00:00Z'}); await e.env.U('R1');
    assert.equal(names(e.log),'rpc:fn_grant_request_sign_set → open:R1'); const a=e.log[0][2];
    assert.equal(a.p_kind,'undecided'); assert(/取消紙本/.test(a.p_contract_note)); assert.equal(a.p_body,null); assert(e.toasts.some(t=>t.includes('已改回'))); });
  await T('取消簽署被資料庫拒絕（例如會員剛簽完 GRANT.SIGNED_LOCKED）：顯示取消失敗，不假裝成功',async()=>{
    const e=mkEnv({ctype:'remote',csigned:null,failRpc:'fn_grant_request_sign_set'}); await e.env.U('R1');
    assert(e.toasts.some(t=>t.includes('取消失敗'))); assert(!e.toasts.some(t=>t.includes('已改回'))); });
  await T('有簽名圖的合約不能取消簽署（前端先擋，不打 RPC）',async()=>{
    const e=mkEnv({ctype:'remote',sig:'data:...'}); await e.env.U('R1'); assert.equal(e.log.length,0); assert(e.toasts.some(t=>t.includes('簽名'))); });
  const isUnsignModal=(m)=>m.length===1&&/<div class="modal-title">請先取消簽署<\/div>/.test(m[0])&&/此合約已選定簽署方式，若要變更簽署方式或修改合約內容，請先取消簽署後再重新操作。/.test(m[0])&&/>我知道了<\/button>/.test(m[0]);
  await T('★ 已送電子簽（未簽回）要改紙本：跳出「請先取消簽署」Modal（標題、內容、「我知道了」按鈕逐字），不呼叫任何 RPC、不用吐司、不自動取消簽署',async()=>{
    const e=mkEnv({ctype:'remote'}); await e.env.S('R1','paper');
    assert(isUnsignModal(e.modals),'modal 內容不符'); assert.equal(e.log.length,0); assert.equal(e.toasts.length,0); assert(!e.log.some(x=>x[0]==='rpc')); });
  await T('★ 紙本已簽回（沒有簽名圖，可取消）要改電子：同一個 Modal',async()=>{
    const e=mkEnv({ctype:'paper',csigned:'2026-11-01T00:00:00Z'}); await e.env.S('R1','remote');
    assert(isUnsignModal(e.modals)); assert.equal(e.log.length,0); assert.equal(e.toasts.length,0); });
  await T('「我知道了」只關窗並回到同一筆的簽署視窗（沿用既有 showModal／closeModal／openGrantApprove，不自動取消簽署）',async()=>{
    const e=mkEnv({ctype:'remote'}); await e.env.S('R1','paper'); assert(/onclick="closeModal\(\);openGrantApprove\('R1'\)"/.test(e.modals[0])); assert(!/grpc|fn_grant_request/.test(e.modals[0])&&e.log.length===0); });
  await T('★ 會員已簽名（有簽名圖）：維持原本「已簽回」吐司，不跳「請先取消簽署」（不誤導成可以取消）',async()=>{
    const e=mkEnv({ctype:'remote',csigned:'2026-11-01T00:00:00Z',sig:'data:...'}); await e.env.S('R1','paper');
    assert.equal(e.modals.length,0); assert(e.toasts.some(t=>t.includes('已經簽回了，不能再改簽署方式'))); assert.equal(e.log.length,0); });
  await T('相同簽署方式再按一次：維持原本吐司提示（冪等、不呼叫 RPC、不跳窗）',async()=>{
    const e=mkEnv({ctype:'remote'}); await e.env.S('R1','remote'); assert.equal(e.modals.length,0); assert(e.toasts.some(t=>t.includes('已經是電子簽了'))); assert.equal(e.log.length,0); });
  await T('★ 資料庫回 GRANT.UNSIGN_FIRST（別台剛送簽、非 UI 路徑）：同樣跳 Modal，不是只有吐司「沒有設定成功」',async()=>{
    const e=mkEnv({same:true,failRpc:'fn_grant_request_sign_set',failCode:'GRANT.UNSIGN_FIRST'}); await e.env.S('R1','paper');
    assert(isUnsignModal(e.modals)); assert(!e.toasts.some(t=>t.includes('沒有設定成功'))); assert.equal(e.pushes.length,0); });
  await T('★ 已送簽的內容（金額／堂數…）在「儲存變更」被資料庫擋下（GRANT.SIGNED_LOCKED）：跳「請先取消簽署」Modal',async()=>{
    const e=mkEnv({failRpc:'fn_grant_request_put',failCode:'GRANT.SIGNED_LOCKED'}); await e.env.F('R1');
    assert(isUnsignModal(e.modals)); assert(!e.toasts.some(t=>t.includes('儲存失敗'))); });
  await T('儲存變更遇到其他錯誤：仍是吐司「儲存失敗」，不跳窗',async()=>{
    const e=mkEnv({failRpc:'fn_grant_request_put',failCode:'VOUCHER.HELD'}); await e.env.F('R1');
    assert.equal(e.modals.length,0); assert(e.toasts.some(t=>t.includes('儲存失敗'))); });
  await T('尚未送簽（undecided）：照舊用畫面資料重生內容（取消簽署後才能改內容再送簽）',async()=>{
    const e=mkEnv(); await e.env.S('R1','paper'); const a=e.log.find(x=>x[1]==='fn_grant_request_sign_set')[2];
    assert.equal(a.p_body,'b'); assert.equal(a.p_amount,9000); });
  await T('現場平板電子簽的殘留程式已移除（_ctSignature、ct-sign-box、電子分支），歷史合約的顯示（electronic 標籤）保留',async()=>{
    assert(!/window\._ctSignature/.test(src)); assert(!/ct-sign-box/.test(src));
    assert(/c\.sign_type==='electronic'\?'ct-tag-e':'ct-tag-p'/.test(src)); assert(/已使用電子簽名（現場平板）/.test(src)); });
  // 會員電子簽
  await T('會員簽名：帶畫面上的 content_rev（p_rev）',async()=>{
    const m=memEnv(); await m.env.D('C1',0); assert.equal(m.calls[0][0],'fn_member_sign_contract'); assert.equal(m.calls[0][1].p_rev,3); });
  await T('資料庫還沒有 content_rev（舊資料庫）：照舊二參數呼叫（不帶 p_rev）',async()=>{
    const m=memEnv({rev:{id:'C1',rev:null}}); await m.env.D('C1',0); assert(!('p_rev' in m.calls[0][1])); });
  await T('另一份合約的殘留版本不會被套用（id 不同就不帶）',async()=>{
    const m=memEnv({rev:{id:'OTHER',rev:9}}); await m.env.D('C1',0); assert(!('p_rev' in m.calls[0][1])); });
  await T('★ CONTRACT.STALE（櫃台剛更新內容）：不當成功、關閉簽名頁、明講請重新開啟確認',async()=>{
    const m=memEnv({resp:{ok:false,error_code:'CONTRACT.STALE'}}); await m.env.D('C1',0);
    assert(m.toasts.some(t=>t.includes('重新開啟')&&t.includes('更新'))); assert(m.acts.includes('closeReader')); assert(!m.toasts.some(t=>/已完成簽署/.test(t))); });
  await T('CONTRACT.NOT_REMOTE（櫃台尚未送出／已改紙本）：明講洽櫃台，不當成功',async()=>{
    const m=memEnv({resp:{ok:false,error_code:'CONTRACT.NOT_REMOTE'}}); await m.env.D('C1',0);
    assert(m.toasts.some(t=>t.includes('洽櫃台'))); assert(!m.toasts.some(t=>/已完成簽署/.test(t))); });
  await T('CONTRACT.REV_REQUIRED（頁面太舊、資料庫已升級）：不當成功，明講重新整理',async()=>{
    const m=memEnv({resp:{ok:false,error_code:'CONTRACT.REV_REQUIRED'}}); await m.env.D('C1',0);
    assert(m.toasts.some(t=>t.includes('重新整理'))); assert(!m.toasts.some(t=>/已完成簽署/.test(t))); });
  await T('memSignContract 載入合約時記下版本（原始碼檢查）',async()=>{ assert(/window\._memSignRev=\{id:c\.id,\s*rev:\(typeof c\.content_rev==='number'\?c\.content_rev:null\)\}/.test(fnSrc('memSignContract'))); });
  await T('列印前重生合約：已送簽（remote／paper）或已簽回的合約只印現有版本，不重寫',async()=>{ const s=src.slice(src.indexOf('列印前重生合約失敗')-3000, src.indexOf('列印前重生合約失敗')); assert(/c\.sign_type==='remote' \|\| c\.sign_type==='paper'\) return ctViewPrint/.test(s)); });
  console.log(n+' passed, 0 failed');
})().catch(e=>{ console.error(e); process.exit(1); });
