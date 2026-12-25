/* 教練請假復原點驗（2026-12-25 業主定案後）：BK-14 已教練請假，備註寫了原課「私人教練」，有代課李教練，新制（當初沒有退堂）。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fixtures-lv-undo.js')));
const a=f.bookings.find(b=>b.id==='BK-14'); if(a){ a.note='12/24 教練請假，改為自主訓練（原：私人教練）'; a.substitute_coach_id='E-C2'; }
module.exports=f;
