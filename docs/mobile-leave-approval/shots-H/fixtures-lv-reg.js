/* 主管登記教練請假點驗（2026-12-25 下午）：沿用 lv-sub，只把 BK-14（張教練的課）移到 18:30，讓下午拍時課程還沒開始。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fixtures-lv-sub.js')));
const b=f.bookings.find(x=>x.id==='BK-14'); b.start_time='18:30'; b.end_time='19:30';
module.exports=f;
