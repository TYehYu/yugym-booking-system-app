/* 教練請假復原點驗：BK-14 是舊制請假（當初退了 1 堂到 TK-2PT），備註有原課「私人教練」。帳本也有這一週的展延紀錄，看確認視窗是否寫會扣回 1 堂、撤回 7 天。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fixtures-lv-undo.js')));
const a=f.bookings.find(b=>b.id==='BK-14'); if(a){ a.note='12/24 教練請假，改為自主訓練（原：私人教練）'; }
f.ticket_logs.push({id:'TL-LVR',ticket_id:'TK-2PT',action:'refund',delta:1,booking_id:'BK-14',operator:'E-MGR',created_at:'2026-12-24T03:00:00.000Z'});
f.ticket_logs.push({id:'TL-LVX',ticket_id:'TK-2PT',action:'adjust',delta:0,booking_id:'BK-14',operator:'E-MGR',note:'2026-12-25 教練請假展延 7 天（2027/11/15 → 2027/11/22）',created_at:'2026-12-24T03:00:00.000Z'});
module.exports=f;
