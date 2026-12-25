/* 會員個人頁其餘分頁點驗：M-1 的交易、其他消費、訓練紀錄。全部虛構，金額與發票號碼都是編的。 */
const f=require('./fx-rs-shared.js');
const ts=d=>new Date(Date.parse('2026-12-26T02:00:00Z')+d*86400000).toISOString();
const P=(o)=>Object.assign({member_id:'M-1',list_price:o.deal_amount,installment_count:1,operator:'E-DESK',payment_status:'paid'},o);
f.purchases=f.purchases.concat([
  P({id:'PU-11',ticket_id:'TK-1PT',plan_name:'教練課 24 堂',deal_amount:36000,payment_method:'transfer',source:'desk',created_at:ts(-40),invoice_number:'ZZ00000001'}),
  P({id:'PU-12',ticket_id:'TK-1GP',plan_name:'團體課 10 堂',deal_amount:4000,payment_method:'cash',source:'desk',created_at:ts(-20)}),
  P({id:'PU-13',plan_name:'乳清蛋白 1 公斤（巧克力）',deal_amount:1280,payment_method:'card',source:'merchandise',created_at:ts(-6),invoice_number:'ZZ00000002'}),
  P({id:'PU-14',plan_name:'自主訓練 10 次',deal_amount:1500,payment_method:'cash',source:'facility_rental',created_at:ts(-3)}),
  P({id:'PU-15',plan_name:'彈力帶組',deal_amount:0,payment_method:'cash',source:'merchandise',created_at:ts(-2),note:'【已作廢 原$450：尺寸拿錯】'}),
  P({id:'PU-16',plan_name:'票券重啟（教練課）',deal_amount:600,payment_method:'split',source:'reactivate',created_at:ts(-1),invoice_number:'ZZ00000003'})
]);
const mk=(id,bk,name,part,tool,d,sets)=>({id,booking_id:bk,member_id:'M-1',coach_id:'E-C1',exercise_name:name,body_part:part,posture:'',tool,reps:sets[0].reps,sets:sets.length,created_at:ts(d),sets_detail:JSON.stringify(sets)});
const bks=f.bookings.filter(b=>b.member_id==='M-1'&&b.status!=='cancelled').map(b=>b.id);
const b2=bks.find(x=>x!=='BK-1')||'BK-1';
f.training_logs=f.training_logs.concat([
  mk('TR-3',b2,'臥推','胸','槓鈴',-7,[{weight:30,reps:10},{weight:32.5,reps:8},{weight:32.5,reps:8}]),
  mk('TR-4',b2,'划船','背','啞鈴',-7,[{weight:12,reps:12},{weight:12,reps:12}]),
  mk('TR-5',b2,'棒式','核心','徒手',-7,[{weight:0,reps:60}]),
  mk('TR-6',b2,'登階','腿','啞鈴',-7,[{weight:8,reps:12},{weight:8,reps:12}])
]);
module.exports=f;
/* 預約紀錄的狀態標籤也要看得到：一堂取消、一堂未到（虛構） */
{ const src=f.bookings.find(b=>b.id==='BK-11');
  f.bookings.push(Object.assign({},src,{id:'BK-PPX',date:'2026-12-20',status:'cancelled',cancelled_by:'E-DESK',cancelled_at:ts(-7)}));
  const s2=f.bookings.find(b=>b.id==='BK-3'); if(s2){ s2.no_show=true; s2.status='booked'; } }
