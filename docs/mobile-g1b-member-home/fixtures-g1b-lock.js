/* G1b 點驗（2026-12-25）：M-1 的 BK-19 是待簽約的預留課（尚未綁票券），看「接下來的課」是否照原課卡寫待簽約。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fixtures-ordinary.js')));
const a=f.bookings.find(b=>b.id==='BK-19'); if(a){ a.pending_contract=true; a.ticket_id=null; }
module.exports=f;
