/* G3 點驗用（2026-12-24 Dot 19:00）：黃小美的自主訓練是不限次卡（總數 9999），另有一張 3 點的一般票；已約兩堂照舊。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fixtures-ordinary.js')));
const T=new Date(new Date(Date.now()+8*3600e3).toISOString().slice(0,10)+'T00:00:00Z'); const D=n=>new Date(T.getTime()+n*864e5).toISOString().slice(0,10);
const base=f.member_tickets.find(t=>t.id==='TK-1SELF');
Object.assign(base,{plan_name:'自主訓練 不限次（月卡）',sessions_total:9999,sessions_remaining:9997,start_date:D(-20),expire_date:D(10)});
f.member_tickets.push(Object.assign({},base,{id:'TK-1SELF-F',plan_name:'自主訓練 3 點',sessions_total:3,sessions_remaining:3,start_date:D(-5),expire_date:D(50)}));
module.exports=f;
