// 首頁「較擠」普通假資料（2026-12-23，Dot 13:00）：較長姓名、家人使用、1V2 兩人課、團課、票券日期較多。全部虛構。
const base=JSON.parse(JSON.stringify(require('./fixtures-ordinary.js')));
function ymd(d){ return d.toISOString().slice(0,10); }
const now=new Date(Date.now()+8*3600e3); const T=new Date(ymd(now)+'T00:00:00Z');
const D=n=>ymd(new Date(T.getTime()+n*86400e3));
const at=(n,hm)=>new Date(Date.parse(D(n)+'T'+hm+':00+08:00')).toISOString();
const mem=id=>base.members.find(m=>m.id===id);
// 較長姓名
mem('M-3').name='歐陽佳蓉'; mem('M-8').name='司馬晴雯'; mem('M-6').name='上官志遠';
// 家人使用：黃小美幫媽媽約的 10:00 教練課 → 卡上顯示「黃小美・媽媽」
base.bookings.forEach(b=>{ if(b.member_id==='M-1'&&b.date===D(0)&&b.start_time==='10:00') b.trial_name='媽媽'; });
// 票券日期較多：吳大明 TK-2PT（方案名「教練課 24 堂」，課卡畫面 24 格），補 14 堂已上、8 堂已約
const tk=base.member_tickets.find(t=>t.id==='TK-2PT'); tk.sessions_remaining=4;
let k=0; for(let d=-60; d<-2; d+=4){ if(k++>=14) break; base.bookings.push({id:'BKD-P'+d,date:D(d),start_time:'14:00',duration:60,coach_id:'E-C1',member_id:'M-2',ticket_id:'TK-2PT',ticket_type_id:'tt_pt',category:'私人教練',format:'1v1',status:'completed',checked_in_at:at(d,'14:05'),created_by:'E-DESK',created_at:at(d-7,'10:00'),venue_unit:'multi_1'}); }
for(let d=2; d<=30; d+=4) base.bookings.push({id:'BKD-F'+d,date:D(d),start_time:'14:00',duration:60,coach_id:'E-C1',member_id:'M-2',ticket_id:'TK-2PT',ticket_type_id:'tt_pt',category:'私人教練',format:'1v1',status:'booked',created_by:'E-DESK',created_at:at(-1,'10:00'),venue_unit:'multi_1'});
// 1V2 兩人課：今天 17:00 張教練，鄭家豪＋上官志遠
base.bookings.push({id:'BKD-2P',date:D(0),start_time:'17:00',duration:60,coach_id:'E-C1',member_id:'M-4',member_ids:['M-4','M-6'],ticket_id:'TK-4PT',ticket_type_id:'tt_pt',category:'私人教練',format:'1V2',status:'booked',created_by:'E-DESK',created_at:at(-2,'10:00'),venue_unit:'multi_3'});
module.exports=base;
