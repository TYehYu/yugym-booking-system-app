/* 教練請假復原點驗：同上（都查得到），另外同一週同一張票還有一堂教練請假（BK-19 改成 12/26、M-2、TK-2PT），看效期那一行寫「保留不動」。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fixtures-lv-undo-ok.js')));
const b=f.bookings.find(x=>x.id==='BK-19'); if(b) Object.assign(b,{member_id:'M-2',ticket_id:'TK-2PT',status:'coach_leave',coach_leave:true,category:'自主訓練'});
module.exports=f;
