/* G3 預約入口對照（2026-12-24 Dot 19:30）：兩批都未生效，起日與到期排序相反——
   甲 1/10 起、1/20 到期（3 點）；乙 1/5 起、3/1 到期（8 點）。圓卡照到期排，甲在前。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fixtures-ordinary.js')));
const T=new Date(new Date(Date.now()+8*3600e3).toISOString().slice(0,10)+'T00:00:00Z'); const D=n=>new Date(T.getTime()+n*864e5).toISOString().slice(0,10);
const base=f.member_tickets.find(t=>t.id==='TK-1SELF'); Object.assign(base,{plan_name:'自主訓練 8 點（乙）',sessions_total:8,sessions_remaining:8,start_date:D(12),expire_date:D(67)});
f.member_tickets.push(Object.assign({},base,{id:'TK-1SELF-H',plan_name:'自主訓練 3 點（甲）',sessions_total:3,sessions_remaining:3,start_date:D(17),expire_date:D(27)}));
f.bookings=f.bookings.filter(b=>!(b.category==='自主訓練'&&b.member_id==='M-1'&&b.date>=D(0)));
module.exports=f;
