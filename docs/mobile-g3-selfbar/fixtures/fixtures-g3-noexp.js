/* G3 點驗用（2026-12-24 Dot 19:57）：兩張都還沒生效、而且都沒有到期日——第一批 1/10 起 3 點（排前面）、另一批 1/5 起 8 點。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fixtures-ordinary.js')));
const T=new Date(new Date(Date.now()+8*3600e3).toISOString().slice(0,10)+'T00:00:00Z'); const D=n=>new Date(T.getTime()+n*864e5).toISOString().slice(0,10);
const base=f.member_tickets.find(t=>t.id==='TK-1SELF');
Object.assign(base,{plan_name:'自主訓練 3 點（1/10 起）',sessions_total:3,sessions_remaining:3,start_date:D(17),expire_date:null});
f.member_tickets.push(Object.assign({},base,{id:'TK-1SELF-J',plan_name:'自主訓練 8 點（1/5 起）',sessions_total:8,sessions_remaining:8,start_date:D(12),expire_date:null}));
f.bookings=f.bookings.filter(b=>!(b.category==='自主訓練'&&b.member_id==='M-1'&&b.date>=D(0)));
module.exports=f;
