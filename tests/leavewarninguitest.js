'use strict';
const fs=require('fs'),vm=require('vm'),assert=require('assert/strict'),cp=require('child_process');
const src=fs.readFileSync(require('path').join(__dirname,'../index.html'),'utf8');
function fn(s,name){const m=new RegExp('(?:async )?function '+name+'\\(').exec(s);assert(m,name);let d=0,i=s.indexOf('{',m.index);for(;;i++){if(s[i]==='{')d++;if(s[i]==='}'&&--d===0)break;}return s.slice(m.index,i+1);}
const old=cp.execFileSync('git',['show','origin/master:index.html'],{cwd:require('path').join(__dirname,'..'),encoding:'utf8',maxBuffer:12*1024*1024});
for(const name of ['earnedLeaveForYear','leaveCashoutHourly','leaveCorrCalc','leaveSendOp','confirmLeaveSettle','confirmLeaveCorrect','saveLeave'])assert.equal(fn(src,name),fn(old,name),name+'的計算或送出流程不可變動');
const nodes={'lc-hourly':{value:'250'},'lc-preview':{innerHTML:''}};
const c={window:{_leaveCorrCtx:{dispFixed:'cash',reducible:0,row:{year:2026,carry_remain:6,earned_remain:30},eff:{disposition:'cash',hourly:200,cashout_hours:36,carryover_hours:0,amount:7200}}},document:{getElementById:id=>nodes[id]}};
vm.createContext(c);vm.runInContext(src.match(/const leaveSg=.*;/)[0]+'\n'+fn(src,'leaveCorrCalc')+'\n'+fn(src,'leaveCorrectPreview'),c);
for(const [hourly,kind,amount,delta,label] of [[250,'up','9,000','+1800','增加'],[180,'down','6,480','−720','減少']]){
 nodes['lc-hourly'].value=String(hourly);c.leaveCorrectPreview();const h=nodes['lc-preview'].innerHTML;
 assert(h.includes('ui-lv-delta--'+kind)&&h.includes(label+'（'+delta+'）')&&h.includes(amount));
 assert(h.includes('ui-lv-delta--same')&&h.includes('未變（0）'));
 assert(h.includes('aria-live="polite"')&&h.includes('請另外核對實際發放'));
}
nodes['lc-hourly'].value='200';c.leaveCorrectPreview();assert(nodes['lc-preview'].innerHTML.includes('都沒有變更'));
assert(src.includes('估算金額，付款前請人事覆核')&&src.includes('離職額度需按到職年資覆核'));
assert(src.includes('color:var(--ui-brand-strong);background:var(--ui-brand-soft)')&&src.includes('color:var(--ui-danger);background:var(--ui-danger-soft)'));
console.log('PASS：新版提醒、正負／零差額與原始計算及RPC流程不變');
