/* Read-only audit probe: actual frontend function in a Node vm, synthetic in-memory edges only.
 * No browser, network, database, credentials, or persistent business writes.
 * A successful probe reproduces a defect; it does not approve the product behavior.
 */
const fs=require('fs'),vm=require('vm'),assert=require('assert'),path=require('path'),crypto=require('crypto'),cp=require('child_process');
const repo=path.resolve(__dirname,'../../..');
// Preserve the original audit counterexample after the product is fixed.
const src=cp.execFileSync('git',['show','61e29db41a7413e769ac200a88fa0ac6f884ad24:index.html'],{cwd:repo,maxBuffer:20000000}).toString();
function extract(name){
  const m=new RegExp('^(?:async\\s+)?function\\s+'+name+'\\s*\\(','m').exec(src);assert(m);
  let body='';for(const line of src.slice(m.index).split('\n')){body+=(body?'\n':'')+line;try{new vm.Script(body);return body;}catch{}}
  throw Error('cannot parse '+name);
}
async function run(failDelete){
  const state={ticket:{id:'AUDIT-LEGACY',member_id:'AUDIT-MEMBER',status:'usable',sessions_total:6,sessions_remaining:6,created_at:'2026-12-04T01:00:00Z'},purchases:[{id:'AUDIT-PURCHASE',ticket_id:'AUDIT-LEGACY',deal_amount:1000}],logs:[],toasts:[],errors:[],attempts:[]};
  const ctx=vm.createContext({
    SESSION:{id:'AUDIT-ACTOR'},TODAY:new Date('2026-12-04T01:00:00Z'),CUR_PAGE:'members',
    cxBusy:()=>()=>{},saleUndoOk:()=>true,ymd:()=> '2026-12-04',
    dbGet:async(table,id)=>{assert.strictEqual(table,'member_tickets');assert.strictEqual(id,state.ticket.id);return structuredClone(state.ticket);},
    dbGetAll:async table=>{if(table==='purchases')return structuredClone(state.purchases);if(['contracts','ticket_grant_requests'].includes(table))return [];throw Error('unexpected read '+table);},
    dbDel:async(table,id)=>{state.attempts.push({table,id});assert.strictEqual(table,'purchases');if(failDelete)throw Error('AUDIT injected purchase deletion failure');state.purchases=state.purchases.filter(p=>p.id!==id);},
    dbPut:async(table,row)=>{assert.strictEqual(table,'member_tickets');state.ticket=structuredClone(row);},
    logTicket:async(...args)=>state.logs.push(args),dbCacheClear:()=>{},
    invVoidForPurchase:async()=>{},closeModal:()=>{},navTo:()=>{},showToast:msg=>state.toasts.push(msg),
    console:{error:(...args)=>state.errors.push(args.map(String).join(' '))}
  });
  vm.runInContext(extract('_doSaleUndo'),ctx);await ctx._doSaleUndo('tk','AUDIT-LEGACY');return state;
}
(async()=>{
  const good=await run(false),bad=await run(true);
  assert.strictEqual(good.purchases.length,0,'successful control deletes purchase');
  assert.strictEqual(good.ticket.status,'refunded');assert(good.toasts.includes('已整筆退回'));
  assert.strictEqual(bad.attempts.length,1,'deletion was attempted');
  assert(bad.errors.some(e=>e.includes('AUDIT injected purchase deletion failure')),'actual catch observed');
  assert.strictEqual(bad.purchases.length,1,'failed deletion leaves purchase');
  assert.strictEqual(bad.purchases[0].deal_amount,1000,'cash row remains unchanged');
  assert.strictEqual(bad.ticket.status,'refunded','later ticket write still happens');
  assert.strictEqual(bad.ticket.sessions_remaining,0);
  assert(bad.toasts.includes('已整筆退回'),'failure still reports success');
  assert(bad.logs.length>0,'legacy route has ticket log: do not call it no audit');
  console.log(JSON.stringify({kind:'FUNCTION_LEVEL_DEFECT_REPRODUCED',source_sha256:crypto.createHash('sha256').update(src).digest('hex'),control:{purchases:good.purchases.length,ticketStatus:good.ticket.status},injected:{purchases:bad.purchases.length,remainingCash:bad.purchases[0].deal_amount,ticketStatus:bad.ticket.status,successToast:true,ticketLogs:bad.logs.length},databaseConnections:0,networkRequests:0},null,2));
})().catch(e=>{console.error(e);process.exitCode=1;});
