/* G3 會員自主訓練摘要列點驗用（2026-12-24）：以 fixtures-ordinary 為底，黃小美（M-1）多兩張自主訓練票——
   ①較早到期的 3 點（12/31 到期）②還沒生效的 8 點（1/5 起），讓摘要列與展開明細看得到「分批效期」。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fixtures-ordinary.js')));
const T=new Date(new Date(Date.now()+8*3600e3).toISOString().slice(0,10)+'T00:00:00Z'); const D=n=>new Date(T.getTime()+n*864e5).toISOString().slice(0,10);
const base=f.member_tickets.find(t=>t.id==='TK-1SELF');
f.member_tickets.push(Object.assign({},base,{id:'TK-1SELF-B',plan_name:'自主訓練 5 點（年末加購）',sessions_total:5,sessions_remaining:3,start_date:D(-10),expire_date:D(7)}));
f.member_tickets.push(Object.assign({},base,{id:'TK-1SELF-C',plan_name:'自主訓練 10 點（新年方案）',sessions_total:10,sessions_remaining:8,start_date:D(12),expire_date:D(100)}));
module.exports=f;
