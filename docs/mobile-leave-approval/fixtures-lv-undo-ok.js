/* 教練請假復原點驗：BK-14 已教練請假，備註有原課「私人教練」、有代課，新制沒退堂，帳本有這一週「教練請假展延 7 天」紀錄 —— 每一項都查得到，可以復原。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fixtures-lv-undo-orig.js')));
const tk=f.member_tickets.find(t=>t.id==='TK-2PT'); if(tk) tk.expire_date='2027-11-22';
f.ticket_logs.push({id:'TL-LVX',ticket_id:'TK-2PT',action:'adjust',delta:0,booking_id:'BK-14',operator:'E-MGR',note:'2026-12-25 教練請假展延 7 天（2027/11/15 → 2027/11/22）',created_at:'2026-12-24T03:00:00.000Z'});
module.exports=f;
