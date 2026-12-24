/* G3 點驗用（2026-12-24 Dot 18:30）：黃小美只有一張「還沒生效」的自主訓練票（1/5 起 8 點），沒有已約的自主訓練。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fixtures-ordinary.js')));
const T=new Date(new Date(Date.now()+8*3600e3).toISOString().slice(0,10)+'T00:00:00Z'); const D=n=>new Date(T.getTime()+n*864e5).toISOString().slice(0,10);
f.member_tickets.forEach(t=>{ if(t.id==='TK-1SELF') Object.assign(t,{plan_name:'自主訓練 10 點（新年方案）',sessions_total:8,sessions_remaining:8,start_date:D(12),expire_date:D(100)}); });
f.bookings=f.bookings.filter(b=>!(b.category==='自主訓練'&&b.member_id==='M-1'&&b.date>=D(0)));
module.exports=f;
