/* G3 點驗用（2026-12-24）：黃小美的自主訓練點數用完、但還有已約的兩堂（摘要列應寫「點數已用完」、沒有預約鈕）。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fixtures-ordinary.js')));
f.member_tickets.forEach(t=>{ if(t.id==='TK-1SELF') t.sessions_remaining=0; });
module.exports=f;
