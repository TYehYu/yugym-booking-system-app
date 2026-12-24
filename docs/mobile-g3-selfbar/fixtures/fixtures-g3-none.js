/* G3 點驗用（2026-12-24）：黃小美沒有任何自主訓練票、也沒有約自主訓練（摘要列不應出現）。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fixtures-ordinary.js')));
f.member_tickets=f.member_tickets.filter(t=>t.id!=='TK-1SELF'); f.bookings=f.bookings.filter(b=>!(b.category==='自主訓練'&&(b.member_id==='M-1')));
module.exports=f;
