/* 教練請假點驗（2026-12-25）：BK-14（張教練的課）有代課李教練；BK-11 的代課是查不到的人（E-XX），看確認視窗是否寫「待核對」。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fixtures-ordinary.js')));
const a=f.bookings.find(b=>b.id==='BK-14'); if(a) a.substitute_coach_id='E-C2';
const c=f.bookings.find(b=>b.id==='BK-11'); if(c) c.substitute_coach_id='E-XX';
module.exports=f;
