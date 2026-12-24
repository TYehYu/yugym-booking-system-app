/* G1b 點驗（2026-12-25）：M-1 之後沒有任何教練課（未來的課全取消、只剩自主訓練），看頂部是否只剩標題。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fixtures-ordinary.js')));
f.bookings.forEach(b=>{ if(b.member_id==='M-1' && b.date>='2026-12-25' && b.category!=='自主訓練') b.status='cancelled'; });
module.exports=f;
