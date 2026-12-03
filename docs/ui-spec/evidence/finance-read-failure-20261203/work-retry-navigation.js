const fs=require('fs'),assert=require('assert');
const {mk,NEWS}=require('./t2.js');
const vm=require('vm');
const oldFunctions=require('./retry-navigation-before-2351.json');
function def(src,name){const m=new RegExp('^(?:async\\s+)?function\\s+'+name+'\\s*\\(','m').exec(src);if(!m)throw Error(name);let acc='';for(const l of src.slice(m.index).split('\n')){acc+=(acc?'\n':'')+l;try{new vm.Script(acc);return acc}catch{}}throw Error(name)}
let BEFORE=NEWS;for(const [name,old] of Object.entries(oldFunctions))BEFORE=BEFORE.replace(def(BEFORE,name),old);
async function probe(src,kind){let release;const late=new Promise(r=>release=r);const m=mk(src,{tab:'today',get:t=>t==='purchases'?late:[]});m.els['fin-body']=m.mkEl('fin-body');m.els['ana-body']=m.mkEl('ana-body');m.ctx.finTodayRetry({disabled:false,textContent:''});if(kind==='page'){delete m.els['fin-body'];m.base.CUR_PAGE='analytics';}m.els['ana-body']=m.mkEl('ana-body');m.els['ana-body'].innerHTML='NEW VIEW';release([]);await new Promise(r=>setTimeout(r,25));return {html:m.els['ana-body'].innerHTML,bookingsReads:m.calls.filter(t=>t==='bookings').length};}
(async()=>{for(const kind of ['page','host']){const old=await probe(BEFORE,kind),now=await probe(NEWS,kind);assert.notStrictEqual(old.html,'NEW VIEW','old control must reproduce bug');assert.strictEqual(now.html,'NEW VIEW');assert.strictEqual(now.bookingsReads,0);console.log('PASS old counterexample + fixed retry '+kind);} })().catch(e=>{console.error(e);process.exitCode=1});
