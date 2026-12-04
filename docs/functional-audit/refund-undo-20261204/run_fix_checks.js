const fs=require('fs'),cp=require('child_process'),path=require('path'),assert=require('assert');
const {extract,createScenario}=require('./harness');
const repo=path.resolve(__dirname,'../../..');
const current=fs.readFileSync(path.join(repo,'index.html'),'utf8');
const old=cp.execFileSync('git',['show','61e29db41a7413e769ac200a88fa0ac6f884ad24:index.html'],{cwd:repo,maxBuffer:20000000}).toString();
const src=extract(current,'_doSaleUndo'),before=extract(old,'_doSaleUndo');
const wrote=s=>s.events.filter(e=>/^(delete|put|log|invoice):/.test(e));
const successful=s=>s.toasts.includes('已整筆退回');
let count=0;
async function check(name,cfg,verify){const c=createScenario(src,cfg);await c.run();verify(c.state);count++;console.log('PASS '+name);}
(async()=>{
  const control=createScenario(before,{failAt:'delete:purchases:SYN-P1'});await control.run();
  assert(successful(control.state));assert.strictEqual(control.state.ticket.status,'refunded');assert.strictEqual(control.state.purchases.length,3);
  console.log('REPRODUCED old false-success control');
  await check('normal legacy complete',{},s=>{
    assert(successful(s));assert.strictEqual(s.ticket.status,'refunded');assert.strictEqual(s.purchases.length,1);assert.strictEqual(s.purchases[0].id,'SYN-OTHER');assert.strictEqual(s.requests[0].status,'cancelled');assert.strictEqual(s.contracts.length,0);
    const first=s.events.findIndex(e=>e.startsWith('delete:'));for(const t of ['purchases','contracts','ticket_grant_requests'])assert(s.events.indexOf('readAll:'+t)<first);
  });
  for(const table of ['purchases','contracts','ticket_grant_requests']){
    for(const malformed of [false,true])await check((malformed?'malformed ':'read failure ')+table,malformed?{malformed:table}:{failAt:'readAll:'+table},s=>{assert.strictEqual(wrote(s).length,0);assert(!successful(s));assert.strictEqual(s.ticket.status,'usable');assert(s.toasts.some(t=>t.includes('退回未完成')));});
  }
  await check('voucher guard preserved',{voucher:true},s=>{assert.strictEqual(wrote(s).length,0);assert(s.toasts.some(t=>t.includes('系統不自動還券')));assert(!successful(s));});
  await check('first delete failure stops everything later',{failAt:'delete:purchases:SYN-P1'},s=>{assert.strictEqual(s.purchases.length,3);assert.strictEqual(s.ticket.status,'usable');assert.deepStrictEqual(wrote(s),['delete:purchases:SYN-P1']);assert(!s.closed);assert(!successful(s));});
  await check('second delete failure acknowledges partial work',{failAt:'delete:purchases:SYN-P2'},s=>{assert.strictEqual(s.purchases.length,2);assert.strictEqual(s.ticket.status,'usable');assert(!s.events.includes('delete:contracts:SYN-C1'));assert(!successful(s));assert(s.toasts.some(t=>t.includes('可能已有部分操作完成')&&t.includes('請勿直接重試')));});
  await check('response loss after committed delete is not retried',{failAt:'delete:purchases:SYN-P1',applyThenFail:true},s=>{assert.strictEqual(s.purchases.length,2);assert.strictEqual(s.events.filter(e=>e==='delete:purchases:SYN-P1').length,1);assert.strictEqual(s.ticket.status,'usable');assert(!successful(s));});
  for(const [name,tag] of [['contract failure','delete:contracts:SYN-C1'],['request failure','put:ticket_grant_requests'],['log failure','log:ticket'],['ticket write failure','put:member_tickets']]){
    await check(name,{failAt:tag},s=>{assert(!successful(s));assert(!s.closed);assert.strictEqual(s.ticket.status,'usable');assert(!s.events.some(e=>e.startsWith('invoice:')));assert(s.toasts.some(t=>t.includes('退回未完成')));});
  }
  await check('invoice uncertainty gets separate warning',{failAt:'invoice:SYN-P1'},s=>{assert.strictEqual(s.ticket.status,'refunded');assert.strictEqual(s.purchases.length,1);assert(!successful(s));assert(s.toasts.some(t=>t.includes('發票狀態未確認')&&t.includes('不要重複退回')));assert(!s.closed);});
  for(const rpc of ['success','replay'])await check('new RPC '+rpc,{rpc},s=>{assert(!s.events.some(e=>e.startsWith('readAll:')));assert.strictEqual(wrote(s).length,0);assert(s.events.includes('clearOp:undo:'+s.id));assert(s.toasts.some(t=>t=== (rpc==='replay'?'這筆之前已經退回過了（沒有重複退）':'已整筆退回')));assert.strictEqual(s.rpcArgs.p_op,s.id.slice(3));});
  await check('RPC error does not fall into legacy',{rpc:'error'},s=>{assert.strictEqual(wrote(s).length,0);assert(!s.events.some(e=>e.startsWith('readAll:')));assert(!successful(s));assert(s.toasts.some(t=>t.startsWith('退回失敗：')));});
  await check('NO_OP fallback still uses guarded legacy',{rpc:'missing',failAt:'delete:purchases:SYN-P1'},s=>{assert(s.events.includes('readAll:purchases'));assert.strictEqual(s.ticket.status,'usable');assert(!successful(s));});
  await check('date guard preserved',{sameDay:false},s=>{assert.strictEqual(wrote(s).length,0);assert(s.toasts.includes('這筆不是今天建立的'));});
  await check('missing ticket preserved',{missingTicket:true},s=>{assert.strictEqual(wrote(s).length,0);assert(s.toasts.includes('找不到這張票券'));});
  await check('plain purchase branch unchanged',{kind:'pur'},s=>{assert(successful(s));assert.strictEqual(s.ticket.status,'usable');assert(!s.purchases.some(p=>p.id==='SYN-P1'));});
  const block=(text,a,b)=>text.slice(text.indexOf(a),text.indexOf(b,text.indexOf(a)));
  assert.strictEqual(block(src,'      if(/^TK-OP','      /* 舊票'),block(before,'      if(/^TK-OP','      /* 舊票'),'new RPC block byte identical');
  assert.strictEqual(block(src,"      const pur=await dbGet('purchases',id);",'    /* ⑥'),block(before,"      const pur=await dbGet('purchases',id);",'    /* ⑥'),'purchase/instalment branch byte identical');
  assert.strictEqual(count,23,'do not silently lose scenarios');
  console.log('23 scenarios passed; old counterexample and protected source blocks verified; zero network/DB calls');
})().catch(e=>{console.error(e);process.exitCode=1;});
