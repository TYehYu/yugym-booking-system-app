/* 教練請假點驗（2026-12-25）：BK-14（張教練的課）已經是教練請假（改成自主訓練），看各身分「取消教練請假（復原）」怎麼出現。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fixtures-ordinary.js')));
const a=f.bookings.find(b=>b.id==='BK-14'); if(a){ a.status='coach_leave'; a.coach_leave=true; a.category='自主訓練'; }
module.exports=f;
