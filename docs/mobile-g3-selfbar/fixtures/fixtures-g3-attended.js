/* G3 點驗用（2026-12-24 Dot 18:30）：點數用完，今天 15:00 那堂已簽到、明天那堂是教練請假改記的 —— 兩堂都不能改時間。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fixtures-ordinary.js')));
const T=new Date(new Date(Date.now()+8*3600e3).toISOString().slice(0,10)+'T00:00:00Z'); const D=n=>new Date(T.getTime()+n*864e5).toISOString().slice(0,10);
f.member_tickets.forEach(t=>{ if(t.id==='TK-1SELF') t.sessions_remaining=0; });
f.bookings.forEach(b=>{ if(b.category==='自主訓練'&&b.member_id==='M-1'){ if(b.date===D(0)) Object.assign(b,{status:'checked_in',checked_in_at:new Date().toISOString()}); if(b.date===D(1)) b.coach_leave=true; } });
module.exports=f;
