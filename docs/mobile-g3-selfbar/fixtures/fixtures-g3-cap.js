/* G3 點驗用（2026-12-24 Dot 18:30）：數量上限——①TK-1SELF 票面剩 10、總數 10，但已約兩堂（舊資料沒扣到），可約只能算 8
   ②再一張 20 點，圓卡會碰到 12 顆顯示上限、出現「＋N」，摘要的數字不受顯示上限影響。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fixtures-ordinary.js')));
const T=new Date(new Date(Date.now()+8*3600e3).toISOString().slice(0,10)+'T00:00:00Z'); const D=n=>new Date(T.getTime()+n*864e5).toISOString().slice(0,10);
const base=f.member_tickets.find(t=>t.id==='TK-1SELF'); base.sessions_total=10; base.sessions_remaining=10;
f.member_tickets.push(Object.assign({},base,{id:'TK-1SELF-D',plan_name:'自主訓練 20 點',sessions_total:20,sessions_remaining:20,start_date:D(-1),expire_date:D(150)}));
module.exports=f;
