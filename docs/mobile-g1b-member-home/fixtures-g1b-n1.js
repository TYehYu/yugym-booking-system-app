/* G1b 補驗（2026-12-25）：M-1 之後只剩 1 堂課（1=0 時連自主訓練、團課都沒有），教練名字與課名刻意很長。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fixtures-ordinary.js')));
const N=1;
const c=f.employees.find(e=>e.id==='E-C1'); if(c){ c.nickname='Maximilian Alexander'; c.name='歐陽詠琳超長名字教練'; }
const t=f.ticket_types.find(x=>x.id==='tt_pt'); if(t){ t.name='一對一私人教練課程（長名稱測試用）'; }
const fut=f.bookings.filter(b=>(b.member_id==='M-1'||(b.member_ids||[]).includes('M-1')) && b.date>='2026-12-25' && b.status==='booked')
  .sort((a,b)=>(a.date+a.start_time).localeCompare(b.date+b.start_time));
let k=0; fut.forEach(b=>{ const self=b.category==='自主訓練'; if(N===0){ b.status='cancelled'; return; } if(self) return; if(k<N) k++; else b.status='cancelled'; });
module.exports=f;
