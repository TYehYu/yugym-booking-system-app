/* G3 點驗用（2026-12-24 Dot 19:35）：12 顆顯示上限全被已約佔滿、但票上還有點數——
   TK-1SELF 總數 30、已約 12 堂（12/24 起每天一堂，含原本兩堂）、票面剩 10。舊版圓卡列只有 12 顆已約＋「＋10」，沒有［＋］。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fixtures-ordinary.js')));
const T=new Date(new Date(Date.now()+8*3600e3).toISOString().slice(0,10)+'T00:00:00Z'); const D=n=>new Date(T.getTime()+n*864e5).toISOString().slice(0,10);
const base=f.member_tickets.find(t=>t.id==='TK-1SELF'); Object.assign(base,{sessions_total:30,sessions_remaining:10,expire_date:D(60)});
const tpl=f.bookings.find(b=>b.category==='自主訓練'&&b.member_id==='M-1'&&b.date===D(1));
for(let i=2;i<12;i++) f.bookings.push(Object.assign({},tpl,{id:'BK-G3F'+i,date:D(i),start_time:'18:00'}));
module.exports=f;
