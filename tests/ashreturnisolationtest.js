const fs=require('fs'),vm=require('vm'),assert=require('assert');
const file=process.argv[2]; if(!file)throw Error('explicit candidate index required');
const source=fs.readFileSync(file,'utf8');
function fn(name){const r=new RegExp('^(?:async )?function '+name+'\\(','m'),m=r.exec(source);assert(m,name);let e=source.indexOf('\n',m.index);if(!source.slice(m.index,e).trimEnd().endsWith('}'))e=source.indexOf('\n}',e)+2;return source.slice(m.index,e);}
const names=['ashReturnIdentity','ashReturnView','ashReturnBegin','ashReturnGet','ashReturnKey','ashReturnValid','ashReturnEnd','ashReturnInvalidate','ashReturnModal','ashReturnClose','ashReturnOpen','ashReturnUI','ashSeatAct','toggleGroupAttend','_toggleGroupAttend','setBkFamUser'];
let pass=0,fail=0;const results=[];
async function test(id,task){try{await task();pass++;results.push({id,status:'PASS'});}catch(e){fail++;results.push({id,status:'FAIL',error:e.stack});}}
function env(){
 let modal=null;const opened=[],closed=[],nav=[],messages=[],writes=[],waiting=new Map();
 const s={Map,Date,SESSION:{id:'staff1',role:'front_desk'},CUR_PAGE:'calendar',calWeekStart:'2026-12-14',_calDays:7,_calViewOffset:0,isMobileLayout:()=>false,
  document:{getElementById:()=>modal},dbGet:async(t,id)=>({id,date:'2026-12-17',start_time:'10:00',attendance:{},status:'booked'}),
  attObj:b=>({...b.attendance}),bkAttOk:()=>true,dbCacheClear:()=>{},onceAct:(key,f)=>f(),showToast:(...a)=>messages.push(a),
  showModal:html=>{if(modal&&modal.dataset.ashReturn)s.ashReturnEnd(s.ashReturnGet(modal.dataset.ashReturn));modal={dataset:{},html};},
  closeModal:()=>{if(modal&&modal.dataset.ashReturn)s.ashReturnEnd(s.ashReturnGet(modal.dataset.ashReturn));closed.push(modal);modal=null;},
  navTo:(...a)=>nav.push(a),cxBusy:()=>()=>{},
  expandBkCard:async(el,id)=>{s.ashReturnInvalidate(id);opened.push(id);},openBookingDetail:id=>opened.push('DETAIL:'+id),
  dbPut:(t,b)=>new Promise((resolve,reject)=>{waiting.set(b.id,{ok:()=>{writes.push({table:t,id:b.id,trial_name:b.trial_name});resolve(b);},bad:()=>reject(Error('injected failure'))});})
 };s.window=s;vm.createContext(s);vm.runInContext('const _ashReturns=new Map(); let _ashReturnSeq=0;\n'+names.map(fn).join('\n'),s);
 return {s,opened,closed,nav,messages,writes,waiting,get modal(){return modal;}};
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
 const ids=results.map(r=>r.id);assert.equal(new Set(ids).size,12);assert.equal(results.length,12);
 console.log(JSON.stringify({input:file,cases:results,pass,fail,scope:'actual extracted functions; synthetic DOM and deferred dbPut; no database or browser'},null,2));process.exitCode=fail?1:0;
})().catch(e=>{console.error(e);process.exitCode=1;});
