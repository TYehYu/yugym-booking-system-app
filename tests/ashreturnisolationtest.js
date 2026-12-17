const fs=require('fs'),vm=require('vm'),assert=require('assert');
const file=process.argv[2]; if(!file)throw Error('explicit candidate index required');
const source=fs.readFileSync(file,'utf8');
function fn(name){const r=new RegExp('^(?:async )?function '+name+'\\(','m'),m=r.exec(source);assert(m,name);let e=source.indexOf('\n',m.index);if(!source.slice(m.index,e).trimEnd().endsWith('}'))e=source.indexOf('\n}',e)+2;return source.slice(m.index,e);}
const names=['ashReturnIdentity','ashReturnView','ashReturnBegin','ashReturnGet','ashReturnKey','ashReturnHasModal','ashReturnValid','ashReturnEnd','ashReturnInvalidate','ashReturnOwns','ashReturnModal','ashReturnClose','ashReturnOpen','ashReturnUI','ashSeatAct','toggleGroupAttend','_toggleGroupAttend','setBkFamUser','holdSettleAfter','holdSettleHandle','holdSettleRun','holdSettleGo','holdSettleSkip','cxBusy','_doBkMoveTicket','openConvertPending','doConvertPending','_doConvertPending','holdSettleStart'];
let pass=0,fail=0;const results=[];
async function test(id,task){try{await task();pass++;results.push({id,status:'PASS'});}catch(e){fail++;results.push({id,status:'FAIL',error:e.stack});}}
function env(){
 let modal=null;const busy=[];const opened=[],closed=[],nav=[],messages=[],writes=[],waiting=new Map();
 const s={Map,Date,SESSION:{id:'staff1',role:'front_desk'},CUR_PAGE:'calendar',calWeekStart:'2026-12-14',_calDays:7,_calViewOffset:0,isMobileLayout:()=>false,
  document:{getElementById:()=>modal},dbGet:async(t,id)=>({id,date:'2026-12-17',start_time:'10:00',attendance:{},status:'booked'}),
  attObj:b=>({...b.attendance}),bkAttOk:()=>true,dbCacheClear:()=>{},onceAct:(key,f)=>f(),showToast:(...a)=>messages.push(a),
  showModal:html=>{vm.runInContext('_ashModalEpoch++',s);if(modal&&modal.dataset.ashReturn)s.ashReturnEnd(s.ashReturnGet(modal.dataset.ashReturn));modal={dataset:{},html};},
  closeModal:()=>{if(modal)vm.runInContext('_ashModalEpoch++',s);if(modal&&modal.dataset.ashReturn)s.ashReturnEnd(s.ashReturnGet(modal.dataset.ashReturn));closed.push(modal);modal=null;},
  navTo:(...a)=>nav.push(a),cxBusy:()=>{busy.push(modal);return ()=>busy.pop();},
  expandBkCard:async(el,id)=>{s.ashReturnInvalidate(id);opened.push(id);},openBookingDetail:id=>opened.push('DETAIL:'+id),
  dbPut:(t,b)=>new Promise((resolve,reject)=>{waiting.set(b.id,{ok:()=>{writes.push({table:t,id:b.id,trial_name:b.trial_name});resolve(b);},bad:()=>reject(Error('injected failure'))});})
 };s.window=s;vm.createContext(s);const busyStub=s.cxBusy;vm.runInContext('const _cxBusyFoot=new WeakMap();const _ashReturns=new Map(); let _ashReturnSeq=0,_ashViewEpoch=0,_ashModalEpoch=0;\n'+names.map(fn).join('\n'),s);s.cxBusy=busyStub;
 return {s,busy,opened,closed,nav,messages,writes,waiting,get modal(){return modal;}};
}
async function ready(e,id){for(let n=0;n<12&&!e.waiting.has(id);n++)await Promise.resolve();assert(e.waiting.has(id),'write boundary reached: '+id);}
async function race(order,failA=false){const e=env(),a=e.s.ashReturnBegin('A');const pa=e.s.ashSeatAct('A','attend','m',a);await ready(e,'A');e.s.ashReturnInvalidate('B');const b=e.s.ashReturnBegin('B');e.s.ashReturnModal(b,'B modal');const pb=e.s.setBkFamUser('B','family',b);await ready(e,'B');
 for(const id of order){e.waiting.get(id)[id==='A'&&failA?'bad':'ok']();await(id==='A'?pa:pb);}
 assert.deepStrictEqual(e.opened,['B']);assert(!e.opened.some(x=>x.startsWith('DETAIL:')));assert(e.writes.some(x=>x.id==='B'&&x.trial_name==='family'));assert.equal(e.writes.some(x=>x.id==='A'),!failA);if(failA)assert(e.messages.some(x=>x[0].includes('injected failure')));
}
(async()=>{
 await test('R3-01',()=>race(['A','B']));await test('R3-02',()=>race(['B','A']));
 await test('R3-03',()=>race(['A','B'],true));await test('R3-04',()=>race(['B','A'],true));
 await test('R3-05',async()=>{const e=env(),a=e.s.ashReturnBegin('A'),b=e.s.ashReturnBegin('A');assert.notEqual(a.key,b.key);await e.s.ashReturnOpen('A',a);assert(e.s.ashReturnValid(b));await e.s.ashReturnOpen('A',b);assert.deepStrictEqual(e.opened,['A','A']);});
 await test('R3-06',async()=>{const e=env(),c=e.s.ashReturnBegin('A'),p=e.s.ashSeatAct('A','attend','m',c);await ready(e,'A');e.s.ashReturnInvalidate(null);e.waiting.get('A').ok();await p;assert.equal(e.writes.length,1);assert.equal(e.opened.length,0);});
 await test('R3-07',async()=>{const e=env(),c=e.s.ashReturnBegin('A');e.s.SESSION={id:'staff2',role:'coach'};await e.s.ashReturnOpen('A',c);assert.equal(e.opened.length,0);});
 await test('R3-08',async()=>{for(const field of ['CUR_PAGE','calWeekStart','_calDays','_calViewOffset']){const e=env(),c=e.s.ashReturnBegin('A');e.s[field]='changed';await e.s.ashReturnOpen('A',c);assert.equal(e.opened.length,0,field);}});
 await test('R3-09',async()=>{const e=env(),c=e.s.ashReturnBegin('A');e.s.ashReturnEnd(c);await e.s.ashReturnOpen('A',e.s.ashReturnGet(c.key));assert.equal(e.opened.length,0);});
 await test('R3-10',async()=>{const e=env();await e.s.ashReturnOpen('A',undefined);assert.deepStrictEqual(e.opened,['DETAIL:A']);});
 await test('R3-11',async()=>{const e=env(),a=e.s.ashReturnBegin('A');e.s.ashReturnModal(a,'A');e.s.ashReturnInvalidate('B');const b=e.s.ashReturnBegin('B');e.s.ashReturnModal(b,'B');e.s.ashReturnClose(a);assert.equal(e.modal.html,'B');assert(e.s.ashReturnValid(b));});
 await test('R3-12',async()=>{const e=env(),a=e.s.ashReturnBegin('A'),b=e.s.ashReturnBegin('B');e.s.ashReturnEnd(a);assert(e.s.ashReturnValid(b));});
 await test('B2-01',async()=>{
   const e=env(),a=e.s.ashReturnBegin('A'),pa=e.s.ashSeatAct('A','attend','m',a);await ready(e,'A');
   const writeA=e.waiting.get('A');e.waiting.delete('A');
   const b=e.s.ashReturnBegin('A');e.s.ashReturnModal(b,'new confirmation');
   const pb=e.s.setBkFamUser('A','new user',b);await ready(e,'A');
   writeA.ok();await pa;assert.equal(e.modal.html,'new confirmation');assert.equal(e.opened.length,0);
   e.waiting.get('A').ok();await pb;assert.deepStrictEqual(e.opened,['A']);assert.equal(e.writes.length,2);
 });
 await test('B2-02',async()=>{
   const e=env(),a=e.s.ashReturnBegin('A'),b=e.s.ashReturnBegin('A');
   e.s.ashReturnModal(b,'new');e.s.ashReturnModal(a,'old');assert.equal(e.modal.html,'new');
   e.s.closeModal();e.s.ashReturnModal(a,'old again');assert.equal(e.modal,null);
 });
 await test('B2-03',async()=>{
   const e=env(),a=e.s.ashReturnBegin('A');e.s.ashReturnModal(a,'one');
   const done=e.s.ashReturnUI(a).cxBusy();assert.equal(e.busy.length,1);
   e.s.ashReturnInvalidate(null);done();done();assert.equal(e.busy.length,0);
   e.s.ashReturnUI(a).cxBusy()();assert.equal(e.busy.length,0);
 });
 await test('B2-04',async()=>{
   const e=env(),a=e.s.ashReturnBegin('A');e.s.ashReturnModal(a,'pick');
   e.s.ashReturnClose(a);e.s.ashReturnModal(a,'confirm');assert.equal(e.modal.html,'confirm');
   e.s.closeModal();assert.equal(e.s.ashReturnGet(a.key).dead,true);
 });
 await test('B2-05',async()=>{
   const e=env(),a=e.s.ashReturnBegin('A');e.s.CUR_PAGE='other';e.s.ashReturnInvalidate(null);
   e.s.CUR_PAGE='calendar';e.s.ashReturnModal(a,'old');assert.equal(e.modal,null);
 });
 await test('B2-06',async()=>{
   const e=env(),a=e.s.ashReturnBegin('A');a.expires=0;await e.s.ashReturnOpen('A',a);
   assert.equal(e.s.ashReturnGet(a.key).dead,true);assert.deepStrictEqual(e.opened,[]);
 });
 await test('B2-07',async()=>{
   const e=env(),a=e.s.ashReturnBegin('A');e.s.ashReturnModal(a,'original');
   const p=e.s.setBkFamUser('A','private name',a);await ready(e,'A');
   e.s.SESSION={id:'staff2',role:'coach'};e.waiting.get('A').ok();await p;
   assert.equal(e.writes.length,1);assert.deepStrictEqual(e.messages,[]);assert.deepStrictEqual(e.opened,[]);
 });
 await test('B3-01',async()=>{
   const e=env(),c=e.s.ashReturnBegin('A');e.s.ashReturnModal(c,'confirm');c.expires=0;
   assert(e.s.ashReturnOwns(c));e.s.closeModal();assert(!e.s.ashReturnOwns(c));
 });
 await test('B3-02',async()=>{
   const buttons=[{disabled:false},{disabled:true}];
   const foot={querySelectorAll:()=>buttons,append:m=>m.live=true};
   const doc={querySelector:()=>foot,createElement:()=>({append(){},remove(){this.live=false;}}),createTextNode:x=>x};
   const busy=new Function('document','const _cxBusyFoot=new WeakMap();'+fn('cxBusy')+';return cxBusy;')(doc);
   for(const reverse of [false,true]){
     const a=busy('A'),b=busy('B');const [first,last]=reverse?[b,a]:[a,b];
     first();first();assert(buttons[0].disabled);last();assert(!buttons[0].disabled);assert(buttons[1].disabled);
   }
 });
 await test('B3-03',async()=>{
   const e=env(),a=e.s.ashReturnBegin('A');
   const pending=e.s.holdSettleHandle({ok:true,rows:[{kind:'bind',date:'2026-12-18'}],plan:{bind:['A'],hold:[],cancel:[]}},'M','T','A',{ui:a});
   e.s.ashReturnInvalidate('B');const b=e.s.ashReturnBegin('B');e.s.ashReturnModal(b,'new modal');
   assert.equal(await pending,false);assert.equal(e.modal.html,'new modal');assert(e.s.ashReturnGet(a.key).dead);
 });
 await test('B3-04',async()=>{
   const e=env(),a=e.s.ashReturnBegin('A');let sends=0;
   e.s.sb={rpc:async()=>{sends++;return {data:{ok:true,bound:['A']}};}};
   await e.s.holdSettleHandle({ok:true,rows:[{kind:'bind',date:'2026-12-18'}],plan:{bind:['A']}},'M','T','A',{ui:a});
   a.expires=0;
   await e.s.holdSettleGo();await e.s.holdSettleGo();
   assert.equal(sends,1);assert.equal(e.modal,null);assert(e.s.ashReturnGet(a.key).dead);
 });
 await test('B3-05',async()=>{
   const e=env(),a=e.s.ashReturnBegin('A'),calls=[];let release;
   e.s.CLOUD=true;e.s.moveErrMsg=x=>x;
   e.s.sb={rpc:(name,args)=>{calls.push(args);return new Promise(r=>{release=r;});}};
   a.move={bid:'A',pick:'source-A',mode:'hold'};
   const p=e.s._doBkMoveTicket(a);assert.equal(calls.length,1);
   e.s.ashReturnInvalidate('B');const b=e.s.ashReturnBegin('B');b.move={bid:'B',pick:'source-B',mode:'cancel'};
   e.s.ashReturnModal(b,'different move');release({data:{ok:true}});await p;
   assert.equal(calls[0].p_from_booking,'source-A');assert.equal(calls[0].p_to_booking,'A');
   assert.equal(b.move.pick,'source-B');assert.equal(e.modal.html,'different move');assert.equal(e.nav.length,0);
 });
 await test('B3-06',async()=>{
   const e=env(),a=e.s.ashReturnBegin('A');const plans=[];
   e.s.sb={rpc:async(n,q)=>{plans.push(JSON.stringify(q.p_expect));if(plans.length===1) throw Error('lost response');return {data:{ok:true,already:true}};}};
   await e.s.holdSettleHandle({ok:true,rows:[{kind:'bind',date:'2026-12-18'}],plan:{bind:['A']}},'M','T','A',{ui:a});
   assert.equal(await e.s.holdSettleGo(),false);assert(e.s.ashReturnOwns(a));assert.equal(await e.s.holdSettleGo(),true);
   assert.equal(plans.length,2);assert.equal(plans[0],plans[1]);assert(e.s.ashReturnGet(a.key).dead);
 });
 await test('B3-07',async()=>{
   const e=env(),a=e.s.ashReturnBegin('A');e.s.dbGet=async()=>({id:'A',pending_contract:false});
   await e.s.openConvertPending('A',null,a);assert(e.s.ashReturnGet(a.key).dead);assert.equal(e.modal,null);
   assert(e.messages.some(x=>x[0].includes('不是待簽約')));
 });
 await test('B3-08',async()=>{
   const e=env(),a=e.s.ashReturnBegin('A');let sends=0;e.s.sb={rpc:async()=>{sends++;}};
   await e.s.holdSettleHandle({ok:true,rows:[{kind:'bind',date:'2026-12-18'}],plan:{bind:['A']}},'M','T','A',{ui:a});
   await e.s.holdSettleSkip();await e.s.holdSettleGo();
   assert.equal(sends,0);assert.equal(e.modal,null);assert(e.s.ashReturnGet(a.key).dead);
 });
 await test('B3-09',async()=>{
   const e=env(),a=e.s.ashReturnBegin('A'),plans=[];
   e.s.sb={rpc:async(n,q)=>{plans.push(q.p_expect.bind[0]);return {data:plans.length===1?
     {ok:false,error_code:'PLAN_CHANGED',rows:[{kind:'bind',date:'2026-12-19'}],plan:{bind:['updated']}}:{ok:true}};}};
   await e.s.holdSettleHandle({ok:true,rows:[{kind:'bind',date:'2026-12-18'}],plan:{bind:['A']}},'M','T','A',{ui:a});
   await e.s.holdSettleGo();assert.deepStrictEqual(plans,['A']);assert(e.s.ashReturnOwns(a));
   await e.s.holdSettleGo();assert.deepStrictEqual(plans,['A','updated']);assert.equal(e.modal,null);
 });
 const ids=results.map(r=>r.id);assert.equal(new Set(ids).size,28);assert.equal(results.length,28);
 console.log(JSON.stringify({input:file,cases:results,pass,fail,scope:'actual extracted functions; synthetic DOM and deferred dbPut; no database or browser'},null,2));process.exitCode=fail?1:0;
})().catch(e=>{console.error(e);process.exitCode=1;});
