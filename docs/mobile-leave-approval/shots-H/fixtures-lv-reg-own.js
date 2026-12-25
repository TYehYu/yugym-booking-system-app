/* 一般教練自己的課（2026-12-25 下午）：沿用 lv-reg，BK-14 拿掉代課，仍是張教練本人 18:30 的課。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fixtures-lv-reg.js')));
const b=f.bookings.find(x=>x.id==='BK-14'); b.substitute_coach_id=null;
module.exports=f;
