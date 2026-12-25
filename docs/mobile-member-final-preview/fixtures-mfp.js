/* 會員端最終預覽（2026-12-25 業主 09:34）：同一位假會員黃小美（M-1）看完整套畫面——
   教練課、團體課（12/30 到期）、自主訓練已生效 6 點＋尚未生效 8 點（D+12 起）、接下來 4 堂課、兩筆訓練紀錄、三則通知；發票設定未填。
   主責教練名字刻意長，看完整姓名換行。全部虛構。 */
const f=JSON.parse(JSON.stringify(require('./fixtures-ordinary.js')));
const T=new Date(new Date(Date.now()+8*3600e3).toISOString().slice(0,10)+'T00:00:00Z'); const D=n=>new Date(T.getTime()+n*864e5).toISOString().slice(0,10);
const c=f.employees.find(e=>e.id==='E-C1'); if(c){ c.nickname='Maximilian Alexander'; c.name='歐陽詠琳'; }
const s=f.member_tickets.find(t=>t.id==='TK-1SELF');
f.member_tickets.push(Object.assign(JSON.parse(JSON.stringify(s)),{id:'TK-1SELF2',plan_name:'自主訓練 10 點（新年方案）',purchase_date:D(-1),start_date:D(12),expire_date:D(100),sessions_total:8,sessions_remaining:8,created_at:D(-1)+'T02:00:00Z',activation_mode:'fixed'}));
f.notifications.push({id:'N-MFP2',recipient_type:'member',recipient_id:'M-1',type:'booking',title:'課程提醒',body:'今天 19:00 團體課（李教練）',read:false,created_at:D(0)+'T01:00:00.000Z'},
  {id:'N-MFP3',recipient_type:'member',recipient_id:'M-1',type:'ticket',title:'票券即將到期',body:'團體課票券 12/30 到期',read:true,created_at:D(-2)+'T01:00:00.000Z'});
module.exports=f;
