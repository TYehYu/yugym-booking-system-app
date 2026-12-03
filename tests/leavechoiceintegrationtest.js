'use strict';
const fs=require('node:fs'),path=require('node:path'),vm=require('node:vm'),assert=require('node:assert/strict');
const src=fs.readFileSync(path.join(__dirname,'..','index.html'),'utf8');
const ui=src.split('/*LEAVE-CHOICE-V4:BEGIN*/')[1].split('/*LEAVE-CHOICE-V4:END*/')[0];
const sender=src.slice(src.indexOf('async function leaveSendOp('),src.indexOf('/* OP_CONFLICT 專屬恢復',src.indexOf('async function leaveSendOp(')));
let passed=0;async function test(name,fn){await fn();passed++;console.log('PASS '+name);}
function app({enabled=true,pending=null,myOverride=null,role='coach'}={}){
 const calls=[],writes=[],toasts=[];let click;let next=0;
 const my=myOverride||{name:'測試員工',year:2026,caseId:'server-case',revision:2,basisRevision:'server-basis',eligibility:'eligible',status:'returned',windowOpen:true,canChoose:true,carryRecordedHours:0,earnedRecordedHours:42,carryRemainingHours:null,earnedRemainingHours:null,missing:['hire_date']};
 const env={window:{FEATURE_FLAGS:{leaveChoiceV4:enabled}},SESSION:{role,id:'worker'},CUR_PAGE:'staff_leave_choices',PAGES:{},C:{innerHTML:''},
  document:{addEventListener:(k,fn)=>{if(k==='click')click=fn;},querySelector:()=>({value:'carry'}),getElementById:()=>null},
  leaveOwner:()=>role+'|worker',leaveNewOp:()=> 'new-op-'+(++next),leavePendKey:x=>'test-'+x,leavePendRead:()=>pending,leaveUnknownSet:(c,x)=>{c.unknown=x;return true;},
  head:()=>'',leaveErrText:e=>e.message,LEAVE_NOPERSIST_NOTE:'NO PERSIST',showToast:x=>toasts.push(x),showModal:()=>{},closeModal:()=>{},
  sb:{rpc:async(name,args)=>{calls.push({name,args});if(name==='fn_leave_my_choice')return {data:my};if(name==='fn_leave_choice_inbox')return {data:[]};if(name==='fn_leave_choice_history')return {data:[]};if(name==='fn_leave_choice_admin')return {data:{isOwner:false,items:[]}};throw Error('unexpected RPC '+name);}},
  leaveSendOp:async(c,name,args)=>{writes.push({name,args});c.unknown=null;return {ok:true};},console};
 env.URL=URL;env.URLSearchParams=URLSearchParams;
 const ctx=vm.createContext(env);vm.runInContext(ui,ctx);
 return {env,ctx,calls,writes,toasts,click:async(action,data={})=>{const el={dataset:{leaveChoiceAction:action,...data}};await click({target:{closest:()=>el},preventDefault(){}});}};
}
(async()=>{
 await test('disabled feature makes no RPC call',async()=>{const a=app({enabled:false});await a.env.PAGES.staff_leave_choices();assert.equal(a.calls.length,0);assert.match(a.env.C.innerHTML,/不能操作新制/);});
 await test('local test opt-in only works with explicit test project',async()=>{const a=app({enabled:false});a.env.window.location={hostname:'127.0.0.1',search:'?leaveChoiceTest=1'};a.env.window.YUGYM_CONFIG={url:'https://kucvxpjatptfckhlxptj.supabase.co'};await a.env.PAGES.staff_leave_choices();assert(a.calls.length>0);});
 await test('local test query cannot opt into production config',async()=>{const a=app({enabled:false});a.env.window.location={hostname:'127.0.0.1',search:'?leaveChoiceTest=1'};a.env.window.YUGYM_CONFIG={url:'https://rlpiomzplckzqnqrvrwc.supabase.co'};await a.env.PAGES.staff_leave_choices();assert.equal(a.calls.length,0);});
 await test('test query on public host does not enable feature',async()=>{const a=app({enabled:false});a.env.window.location={hostname:'example.com',search:'?leaveChoiceTest=1'};a.env.window.YUGYM_CONFIG={url:'https://kucvxpjatptfckhlxptj.supabase.co'};await a.env.PAGES.staff_leave_choices();assert.equal(a.calls.length,0);});
 await test('self page reads whitelisted RPCs, not employee tables',async()=>{const a=app();await a.env.PAGES.staff_leave_choices();assert.deepEqual(a.calls.map(x=>x.name),['fn_leave_my_choice','fn_leave_choice_inbox','fn_leave_choice_history']);assert.match(a.env.C.innerHTML,/到職日待補/);});
 await test('submit uses server case/version/basis and has no actor or test clock',async()=>{const a=app();await a.env.PAGES.staff_leave_choices();await a.click('submit-choice');const w=a.writes[0];assert.equal(w.name,'fn_leave_choice_action');assert.equal(w.args.p_case,'server-case');assert.equal(w.args.p_revision,2);assert.equal(w.args.p_basis,'server-basis');assert.equal(w.args.p_choice,'carry');assert.equal(w.args.actor,undefined);assert.equal(w.args.p_clock,undefined);});
 await test('pending retry sends exact stored request, not current view values',async()=>{const original={p_op:'old-op',p_case:'old-case',p_action:'choose',p_revision:0,p_choice:'cash',p_basis:'old-basis',p_reason:null};const a=app({pending:{name:'fn_leave_choice_action',json:JSON.stringify(original)}});await a.env.PAGES.staff_leave_choices();assert.doesNotMatch(a.env.C.innerHTML,/data-leave-choice-action="submit-choice"/);await a.click('retry');assert.deepEqual(JSON.parse(JSON.stringify(a.writes[0].args)),original);});
 await test('non-owner admin cannot open owner offer form',async()=>{const a=app({role:'admin'});await a.env.PAGES.staff_leave_choices();await a.click('offer',{emp:'x'});assert.equal(a.writes.length,0);assert.doesNotMatch(a.env.C.innerHTML,/data-leave-choice-action="offer"/);});
 await test('member has no staff UI RPC access',async()=>{const a=app({role:'member'});await a.env.PAGES.staff_leave_choices();assert.equal(a.calls.length,0);});
 async function senderCase(code,proves,baseKind='absent',saved=true){
  const env={JSON,Array,leavePendRead:()=>null,leaveUnknownSet:(c,v)=>{c.unknown=v;return true;},leaveNewOp:()=> 'renewed',leaveErrKind:()=>baseKind,leaveRpc:async()=>{const e=Error(code);e.code=code;e.pgcode='P0001';throw e;}};
  const c={op:'old',provesAbsent:proves,unknown:saved?{name:'rpc',json:'{"p_op":"old"}'}:null};const ctx=vm.createContext(env);vm.runInContext(sender,ctx);return {r:await ctx.leaveSendOp(c,'rpc',{p_op:'new'}),c};
 }
 await test('legacy sender classification unchanged when no override',async()=>assert.equal((await senderCase('LEAVE.NOT_APPLICABLE')).r.state,'proven_absent'));
 await test('new RPC early eligibility refusal never proves old request absent',async()=>{const x=await senderCase('LEAVE.NOT_APPLICABLE',['LEAVE.STALE']);assert.equal(x.r.state,'unresolved_rejected');assert(x.c.unknown);});
 await test('post-replay WINDOW_CLOSED proves no old write for this new RPC',async()=>assert.equal((await senderCase('LEAVE.WINDOW_CLOSED',['LEAVE.WINDOW_CLOSED'],'rejected')).r.state,'proven_absent'));
 await test('new sender stale rejection clears only allowed provenance',async()=>assert.equal((await senderCase('LEAVE.STALE',['LEAVE.STALE'])).r.state,'proven_absent'));
 await test('unknown transport failure keeps frozen original request',async()=>{const x=await senderCase('network',['LEAVE.STALE'],'unknown');assert.equal(x.r.state,'unknown');assert(x.c.unknown);});
 console.log(passed+' passed; actual inline module and sender, mocked RPC transport');
})().catch(e=>{console.error(e);process.exitCode=1;});
