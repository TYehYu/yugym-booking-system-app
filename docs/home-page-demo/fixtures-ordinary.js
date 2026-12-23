// 首頁「普通假資料」（2026-12-23，Dot 12:00）：在共用假資料上加一份同時餵首頁數字與完整名單的資料。
// 全部虛構，不接任何真庫。只加資料，不改任何業務計算。
const base=JSON.parse(JSON.stringify(require('./fixtures.js')));
function ymd(d){ return d.toISOString().slice(0,10); }
const now=new Date(Date.now()+8*3600e3); const T=new Date(ymd(now)+'T00:00:00Z');
const D=n=>ymd(new Date(T.getTime()+n*86400e3));
const at=(n,hm)=>new Date(Date.parse(D(n)+'T'+hm+':00+08:00')).toISOString();
const ymBack=k=>{ const d=new Date(Date.UTC(T.getUTCFullYear(),T.getUTCMonth()-k,1)); return ymd(d).slice(0,7); };
const tk=id=>base.member_tickets.find(t=>t.id===id);
const bk=(date,time,coach,mid,tkid,cat,o)=>Object.assign({id:'BKO-'+date+'-'+time+'-'+(mid||o&&o.trial_name),date,start_time:time,duration:60,coach_id:coach,member_id:mid,ticket_id:tkid,ticket_type_id:cat==='私人教練'?'tt_pt':'tt_trial',category:cat,format:cat==='私人教練'?'1v1':null,status:'booked',created_by:'E-DESK',created_at:at(-3,'10:00')},o||{});

// ① 今日收款提醒（同一份資料同時算首頁數字與名單）
//   蔡宜君：TK-5PT 剩 0 堂，今天 09:00 是最後一堂、之後沒有排課 → 「教練課・續課」
tk('TK-5PT').sessions_remaining=0; tk('TK-5PT').status='used_up';
base.bookings.forEach(b=>{ if(b.member_id==='M-5'&&b.date>D(0)) { b.status='cancelled'; b.cancel_reason='會員改期'; b.cancelled_at=at(-1,'12:00'); } });
//   游先生（體驗）先卡位未收款 → 「待收款・體驗」
base.bookings.forEach(b=>{ if(b.trial_name==='游先生'&&b.date===D(0)) b.pending_contract=true; });
//   新客戶林小姐 16:00 教練課先卡位未簽約 → 「新客戶簽約・教練課」
base.bookings.push(bk(D(0),'16:00','E-C2',null,null,'私人教練',{trial_name:'林小姐',trial_phone:'0933000222',pending_contract:true,venue_unit:'multi_2'}));

// ② 本月即將降級名單：主顧客（tier_epoch）、3 個月前那個月上滿 4 堂、之後兩個月都沒滿、本月也還沒滿 → 進名單
const ym3=ymBack(3);
[['M-4','E-MGR','TK-4PT'],['M-8','E-C2','TK-8PT'],['M-7','E-C1',null]].forEach(([mid,coach,tkid])=>{
  const m=base.members.find(x=>x.id===mid); m.tier_epoch=true;
  for(const day of ['05','12','19','26']) base.bookings.push(bk(ym3+'-'+day,'10:00',coach,mid,null,'私人教練',{status:'completed',checked_in_at:ym3+'-'+day+'T02:05:00Z',venue_unit:'multi_1'}));
});
base.members.find(x=>x.id==='M-7').default_coach_id=null;

// ③ 今日營收：一筆售票（刷卡、有發票）＋一筆場地租借（現金、無發票）＋一筆商品（匯款、無發票）
base.member_tickets.push({id:'TK-6PT',member_id:'M-6',ticket_type_id:'tt_pt',source_plan_id:'PL-PT12',plan_name:'教練課 12 堂',format:'1v1',source:'purchase',purchase_date:D(0),start_date:D(0),expire_date:D(180),
  sessions_total:12,sessions_remaining:12,status:'usable',unit_price:1600,amount_paid:19200,sold_by:'E-C1',sale_kind:'new',invoice_status:'cloud',created_at:at(0,'11:20')});
base.purchases.push({id:'PU-O1',member_id:'M-6',plan_id:'PL-PT12',ticket_id:'TK-6PT',plan_name:'教練課 12 堂',list_price:19200,deal_amount:19200,payment_method:'card',installment_count:1,operator:'E-DESK',source:'backoffice',created_at:at(0,'11:20'),ticket_type_id:'tt_pt',invoice_number:'ZZ00000001'});
base.purchases.push({id:'PU-O2',member_id:null,buyer_name:'外部教練',plan_name:'場地租借 1 小時',list_price:600,deal_amount:600,payment_method:'cash',installment_count:1,operator:'E-DESK',source:'facility_rental',created_at:at(0,'15:10')});
base.purchases.push({id:'PU-O3',member_id:'M-1',plan_name:'高蛋白飲',list_price:450,deal_amount:450,payment_method:'transfer',installment_count:1,operator:'E-DESK',source:'merchandise',created_at:at(0,'16:30')});
module.exports=base;
