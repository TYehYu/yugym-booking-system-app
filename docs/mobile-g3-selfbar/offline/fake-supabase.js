/* G3 會員自主訓練摘要列點驗包沿用（2026-12-24）：多了 ?g3=1～9 的情境（見下方 G3 註解）與 employees_public。
   PR #9 真機點驗用「假資料測試版」的資料層（2026-12-22）——
   取代 supabase-js：全部是虛構資料（王小蓉＝管理員、陳主管＝主管、林櫃台＝櫃檯、張教練＝教練、黃小美＝會員），
   只存在這台手機的記憶體裡，不連任何資料庫。這個檔案由 serve-fake.ps1／build-offline.js 掛進候選頁，請勿用在正式站。 */
(function(){
  var S; try{ S=JSON.parse(localStorage.getItem('yugymFake')||'null'); }catch(e){}
  if(!S||!S.sc) S={role:'member',sc:{},fail:false,failSet:'all'};
  /* 快速場景（?scene=1～5）：一鍵設定角色與情境，開好就停在要看的那一頁（2026-12-22 Dot：給魚先森的 3–5 個場景） */
  var SCENES={
    '1':{role:'member',sc:{zero:true},fail:false},
    '2':{role:'coach',sc:{},fail:true,failOnce:true},
    '3':{role:'desk',sc:{legacy:true,groupbuy:true},fail:false},
    '4':{role:'member',sc:{full:true},fail:false},
    '5':{role:'member',sc:{inst:true},fail:false}};
  /* 返回鍵點驗包（2026-12-24）：?role=member|coach|manager|desk|admin 直接用該身分開，不帶任何情境 */
  try{ var _r=String(location.search||'').match(/[?&]role=(member|coach|manager|desk|admin)\b/); if(_r){ S={role:_r[1],sc:{},fail:false,failSet:'all'};
    try{ localStorage.setItem('yugymFake',JSON.stringify(S)); }catch(e){} } }catch(e){}
  try{ var _m=String(location.search||'').match(/[?&]scene=(\d)/); if(_m&&SCENES[_m[1]]){ var _c=SCENES[_m[1]];
    S={role:_c.role,sc:_c.sc,fail:_c.fail,failSet:'all',failOnce:!!_c.failOnce,scene:_m[1]};
    try{ localStorage.setItem('yugymFake',JSON.stringify(S)); }catch(e){} window.__FAKE_SCENE=_m[1]; } }catch(e){}
  window.__FAKE_SET=S;
  var module={exports:{}};
// 假資料（全部虛構）。今天以台北時間計。
function ymd(d){ return d.toISOString().slice(0,10); }
const now=new Date(Date.now()+8*3600e3); const T=new Date(ymd(now)+'T00:00:00Z');
const D=n=>ymd(new Date(T.getTime()+n*86400e3));
const ts=n=>new Date(T.getTime()+n*86400e3-8*3600e3+10*3600e3).toISOString();
const E=(o)=>Object.assign({status:'active',employment_type:'full_time',can_teach:true,is_manager:false,is_supervisor:false,need_punch:false,need_duty:false,must_setup:false,hire_date:'2025-03-01',gender:'female',pay_rate:0,pt_rate:600,group_rate:400,duty_hourly:190,base_salary:30000,annual_leave_total:7,annual_leave_used:2,line_notify:true,count_salary:true,created_at:'2025-03-01T00:00:00Z'},o);
const employees=[
 E({id:'E-ADMIN',auth_id:'00000000-0000-0000-0000-0000000000a1',name:'王小蓉',nickname:'RONG',phone:'0911000001',role:'admin',emp_no:'A01',job_title:'負責人',duty_order:1}),
 E({id:'E-MGR',auth_id:'00000000-0000-0000-0000-0000000000a2',name:'陳主管',nickname:'KEVIN',phone:'0911000002',role:'coach',is_manager:true,need_duty:true,need_punch:true,gender:'male',emp_no:'C01',job_title:'店長',duty_order:2}),
 E({id:'E-DESK',auth_id:'00000000-0000-0000-0000-0000000000a3',name:'林櫃台',nickname:'AMY',phone:'0911000003',role:'front_desk',can_teach:false,need_punch:true,employment_type:'part_time',emp_no:'F01',job_title:'櫃台',duty_order:5}),
 E({id:'E-C1',auth_id:'00000000-0000-0000-0000-0000000000a4',name:'張教練',nickname:'JACK',phone:'0911000004',role:'coach',need_duty:true,need_punch:true,gender:'male',emp_no:'C02',job_title:'教練',duty_order:3}),
 E({id:'E-C2',auth_id:'00000000-0000-0000-0000-0000000000a5',name:'李教練',nickname:'LULU',phone:'0911000005',role:'coach',need_duty:true,need_punch:true,emp_no:'C03',job_title:'教練',duty_order:4}),
];
const M=(id,name,ph,g,o)=>Object.assign({id,name,phone:ph,gender:g,status:'active',source:'google',created_at:'2026-01-10T00:00:00Z',birthday:'1990-05-05',line_notify:true,credit_balance:0,tags:[],must_setup:false},o||{});
const members=[
 M('M-1','黃小美','0922000001','female',{auth_id:'00000000-0000-0000-0000-0000000000b1',default_coach_id:'E-C1',is_pt:true,credit_balance:1200}),
 M('M-2','吳大明','0922000002','male',{default_coach_id:'E-C1',is_pt:true}),
 M('M-3','周小芳','0922000003','female',{default_coach_id:'E-C2',is_pt:true}),
 M('M-4','鄭家豪','0922000004','male',{default_coach_id:'E-MGR',is_pt:true}),
 M('M-5','蔡宜君','0922000005','female',{default_coach_id:'E-ADMIN',is_pt:true}),
 M('M-6','許志明','0922000006','male'),
 M('M-7','劉雅婷','0922000007','female'),
 M('M-8','楊冠宇','0922000008','male',{default_coach_id:'E-C2',is_pt:true}),
];
const ticket_types=[{"id":"tt_massage","name":"運動按摩","category":"運動按摩","requires_coach":true,"member_bookable":true,"active":true,"validity_mode":"purchase","sellable":true,"is_legacy":false,"benefit_type":"massage_session","time_restricted":false},
{"id":"tt_friendly","name":"友善教練課","category":"私人教練","requires_coach":true,"member_bookable":true,"active":true,"validity_mode":"purchase","sellable":true,"is_legacy":false,"benefit_type":"friendly_session","time_restricted":false},
{"id":"tt_pt","name":"教練課","category":"私人教練","requires_coach":true,"member_bookable":true,"active":true,"validity_mode":"purchase","sellable":true,"is_legacy":false,"sort_order":14,"benefit_type":"coaching_session","time_restricted":false},
{"id":"tt_group","name":"團體課","category":"小班肌力","requires_coach":false,"member_bookable":true,"active":true,"validity_mode":"purchase","sellable":true,"is_legacy":false,"benefit_type":"group_session","time_restricted":false},
{"id":"tt_self","name":"自主訓練","category":"自主訓練","requires_coach":false,"member_bookable":true,"active":true,"validity_mode":"purchase","sellable":true,"is_legacy":false,"benefit_type":"training_pass","time_restricted":false},
{"id":"tt_trial","name":"體驗課","category":"體驗","requires_coach":false,"member_bookable":true,"active":true,"validity_mode":"purchase","sellable":true,"is_legacy":false,"benefit_type":"none","time_restricted":false}];
const course_plans=[
 {id:'PL-PT12',name:'教練課 12 堂',ticket_type_id:'tt_pt',format:'1v1',unit_price:1600,sessions_base:12,sessions_bonus:0,valid_days:180,active:true,plan_type:'general',installment:true,member_applyable:true,archived:false},
 {id:'PL-PT24',name:'教練課 24 堂',ticket_type_id:'tt_pt',format:'1v1',unit_price:1500,sessions_base:24,sessions_bonus:2,valid_days:365,active:true,plan_type:'general',installment:true,member_applyable:true,archived:false},
 {id:'PL-GP10',name:'團體課 10 堂',ticket_type_id:'tt_group',format:null,unit_price:400,sessions_base:10,sessions_bonus:0,valid_days:90,active:true,plan_type:'general',installment:false,member_applyable:true,archived:false},
 {id:'PL-SELF10',name:'自主訓練 10 點',ticket_type_id:'tt_self',format:null,unit_price:250,sessions_base:10,sessions_bonus:0,valid_days:60,active:true,plan_type:'general',installment:false,member_applyable:true,archived:false},
 {id:'PL-MS1',name:'運動按摩 1 次',ticket_type_id:'tt_massage',format:'1v1',unit_price:1500,sessions_base:1,sessions_bonus:0,valid_days:28,active:true,plan_type:'general',installment:false,member_applyable:false,archived:false},
];
const venues=[{id:'treadmill',name:'跑步機',capacity:2,categories:['自主訓練'],active:true,sort_order:0},{id:'multi',name:'史密斯訓練架',capacity:3,categories:['私人教練','體驗'],active:true,sort_order:1},{id:'group',name:'團課教室',capacity:1,categories:['小班肌力'],active:true,sort_order:3}];
const TK=(id,mid,tt,plan,fmt,total,rem,start,exp,o)=>Object.assign({id,member_id:mid,ticket_type_id:tt,source_plan_id:plan,plan_name:(course_plans.find(p=>p.id===plan)||{}).name,format:fmt,source:'purchase',purchase_date:start,start_date:start,expire_date:exp,sessions_total:total,sessions_remaining:rem,status:rem>0?'usable':'used_up',payment_status:'paid',invoice_status:'issued',created_at:start+'T02:00:00Z',unit_price:1600,amount_paid:1600*total,valid_days:180,shared_with:[],activation_mode:'purchase'},o||{});
const member_tickets=[
 TK('TK-1PT','M-1','tt_pt','PL-PT12','1v1',12,8,D(-60),D(120)),
 TK('TK-1SELF','M-1','tt_self','PL-SELF10',null,10,6,D(-20),D(40),{unit_price:250,amount_paid:2500}),
 TK('TK-1GP','M-1','tt_group','PL-GP10',null,10,5,D(-30),D(5),{unit_price:400,amount_paid:4000}),
 TK('TK-2PT','M-2','tt_pt','PL-PT24','1v1',26,20,D(-40),D(325)),
 TK('TK-3PT','M-3','tt_pt','PL-PT12','1v1',12,2,D(-150),D(30)),
 TK('TK-4PT','M-4','tt_pt','PL-PT12','1v1',12,11,D(-10),D(170),{installment:{periods:3,paid:1,per:4},unlocked_sessions:4,payment_status:'partial'}),
 TK('TK-5PT','M-5','tt_pt','PL-PT12','1v1',12,6,D(-90),D(90)),
 TK('TK-6GP','M-6','tt_group','PL-GP10',null,10,9,D(-5),D(85)),
 TK('TK-7GP','M-7','tt_group','PL-GP10',null,10,3,D(-70),D(20)),
 TK('TK-8PT','M-8','tt_pt','PL-PT24','1v1',26,25,D(-3),D(362)),
];
let bid=0; const BK=(date,time,coach,mid,tk,tt,cat,o)=>Object.assign({id:'BK-'+(++bid),date,start_time:time,duration:60,coach_id:coach,member_id:mid,ticket_id:tk,ticket_type_id:tt,category:cat,format:cat==='私人教練'?'1v1':null,status:'booked',created_by:'E-DESK',created_at:ts(-7),member_ids:[],attendance:{},venue_unit:cat==='小班肌力'?'group_1':(cat==='自主訓練'?'treadmill_1':'multi_1')},o||{});
const bookings=[];
for(const d of [-14,-7,-3,-1]){ bookings.push(BK(D(d),'10:00','E-C1','M-1','TK-1PT','tt_pt','私人教練',{status:'completed',checked_in_at:ts(d)})); bookings.push(BK(D(d),'19:00','E-C2','M-3','TK-3PT','tt_pt','私人教練',{status:'completed',checked_in_at:ts(d),venue_unit:'multi_2'})); }
bookings.push(BK(D(-2),'18:00','E-C1','M-2','TK-2PT','tt_pt','私人教練',{status:'completed',checked_in_at:ts(-2),no_show:true}));
// today
bookings.push(BK(D(0),'09:00','E-ADMIN','M-5','TK-5PT','tt_pt','私人教練',{venue_unit:'multi_1'}));
bookings.push(BK(D(0),'10:00','E-C1','M-1','TK-1PT','tt_pt','私人教練',{venue_unit:'multi_1'}));
bookings.push(BK(D(0),'10:00','E-C2','M-3','TK-3PT','tt_pt','私人教練',{venue_unit:'multi_2'}));
bookings.push(BK(D(0),'11:00','E-MGR','M-4','TK-4PT','tt_pt','私人教練',{venue_unit:'multi_3'}));
bookings.push(BK(D(0),'14:00','E-C1','M-2','TK-2PT','tt_pt','私人教練',{venue_unit:'multi_1'}));
bookings.push(BK(D(0),'15:00',null,'M-1','TK-1SELF','tt_self','自主訓練',{venue_unit:'treadmill_1',coach_id:null,created_by:'M-1'}));
bookings.push(BK(D(0),'19:00','E-C2',null,null,'tt_group','小班肌力',{member_ids:['M-1','M-6','M-7'],attendance:{},max_heads:5,venue_unit:'group_1'}));
bookings.push(BK(D(0),'20:00','E-C1',null,null,'tt_trial','體驗',{trial_name:'游先生',trial_phone:'0933000111',member_id:null,ticket_id:null,venue_unit:'multi_2'}));
bookings.push(BK(D(0),'18:00','E-C2','M-8','TK-8PT','tt_pt','私人教練',{venue_unit:'multi_2'}));
// upcoming
for(const d of [1,2,3,5,7]){ bookings.push(BK(D(d),'10:00','E-C1','M-1','TK-1PT','tt_pt','私人教練')); bookings.push(BK(D(d),'18:00','E-C2','M-3','TK-3PT','tt_pt','私人教練',{venue_unit:'multi_2'})); bookings.push(BK(D(d),'19:00','E-MGR','M-4','TK-4PT','tt_pt','私人教練',{venue_unit:'multi_3'})); }
bookings.push(BK(D(2),'19:00','E-C2',null,null,'tt_group','小班肌力',{member_ids:['M-6','M-7'],max_heads:5}));
bookings.push(BK(D(1),'16:00',null,'M-1','TK-1SELF','tt_self','自主訓練',{coach_id:null,created_by:'M-1'}));
bookings.push(BK(D(4),'11:00','E-ADMIN','M-5','TK-5PT','tt_pt','私人教練'));
bookings.push(BK(D(1),'12:00','E-C1','M-2','TK-2PT','tt_pt','私人教練',{status:'cancelled',cancelled_at:ts(-1),cancel_reason:'會員改期'}));
const ticket_logs=bookings.filter(b=>b.status==='completed'&&b.ticket_id).map((b,i)=>({id:'TL-'+i,ticket_id:b.ticket_id,action:'deduct',delta:-1,booking_id:b.id,operator:b.coach_id,created_at:b.checked_in_at}));
const shifts=[]; let sid=0;
for(let d=-6; d<=7; d++){ const dd=D(d);
  shifts.push({id:'SH-'+(++sid),emp_id:'E-DESK',date:dd,start_time:'13:00',end_time:'21:00',hours:8,created_by:'E-ADMIN',created_at:ts(-10)});
  shifts.push({id:'SH-'+(++sid),emp_id:'E-C1',date:dd,start_time:'09:00',end_time:'13:00',hours:4,created_by:'E-ADMIN',created_at:ts(-10)});
  shifts.push({id:'SH-'+(++sid),emp_id:'E-MGR',date:dd,start_time:'17:00',end_time:'21:00',hours:4,created_by:'E-ADMIN',created_at:ts(-10)}); }
const attendance=[];
for(let d=-6; d<=-1; d++){ attendance.push({id:'AT-D'+d,emp_id:'E-DESK',emp_name:'林櫃台',date:D(d),clock_in:'12:56',clock_out:'21:03',work_hours:8,created_at:ts(d)}); attendance.push({id:'AT-C'+d,emp_id:'E-C1',emp_name:'張教練',date:D(d),clock_in:'08:58',clock_out:'13:01',work_hours:4,created_at:ts(d)}); }
const notifications=[
 {id:'N-1',recipient_type:'member',recipient_id:'M-1',type:'booking',title:'預約成功',body:'明天 10:00 教練課（張教練）',read:false,created_at:ts(-1)},
 {id:'N-2',recipient_type:'coach',recipient_id:'E-C1',type:'booking',title:'新預約',body:'黃小美 預約了明天 10:00',read:false,created_at:ts(-1)},
 {id:'N-3',recipient_type:'coach',recipient_id:'E-C2',type:'booking',title:'會員取消',body:'周小芳 取消了一堂',read:true,created_at:ts(-2)},
];
const training_logs=[{id:'TR-1',booking_id:'BK-1',member_id:'M-1',coach_id:'E-C1',exercise_name:'深蹲',body_part:'腿',posture:'背槓',tool:'槓鈴',reps:8,sets:4,note:'膝蓋注意內夾',created_at:ts(-14),sets_detail:JSON.stringify([{weight:40,reps:8},{weight:45,reps:8},{weight:45,reps:8},{weight:50,reps:6}])},{id:'TR-2',booking_id:'BK-1',member_id:'M-1',coach_id:'E-C1',exercise_name:'羅馬尼亞硬舉',body_part:'臀腿',posture:'',tool:'槓鈴',reps:10,sets:3,created_at:ts(-14),sets_detail:JSON.stringify([{weight:30,reps:10},{weight:35,reps:10},{weight:35,reps:10}])}];
const purchases=[{id:'PU-1',member_id:'M-8',plan_id:'PL-PT24',ticket_id:'TK-8PT',plan_name:'教練課 24 堂',list_price:36000,deal_amount:36000,payment_method:'credit_card',installment_count:1,operator:'E-DESK',source:'desk',created_at:ts(-3),ticket_type_id:'tt_pt',payment_status:'paid',invoice_type:'cloud',coach_id:'E-C2'},{id:'PU-2',member_id:'M-6',plan_id:'PL-GP10',ticket_id:'TK-6GP',plan_name:'團體課 10 堂',list_price:4000,deal_amount:4000,payment_method:'cash',installment_count:1,operator:'E-DESK',source:'desk',created_at:ts(-5),ticket_type_id:'tt_group',payment_status:'paid',coach_id:'E-C2'}];
const duty_slots=[]; for(let wd=0; wd<7; wd++){ duty_slots.push({id:`DS-W${wd}-am`,weekday:wd,date:null,segment:'am',coach_ids:['E-C1']}); duty_slots.push({id:`DS-W${wd}-pm`,weekday:wd,date:null,segment:'pm',coach_ids:['E-C2']}); duty_slots.push({id:`DS-W${wd}-ev`,weekday:wd,date:null,segment:'ev',coach_ids:['E-MGR']}); }
const punch_requests=[{id:'PR-1',emp_id:'E-C1',emp_name:'張教練',date:D(-2),clock_in:'09:00',clock_out:null,reason:'忘記打卡',status:'pending',created_at:ts(-1),requested_by:'E-C1'}];
const salary_history=[{id:'SAL-1',emp_id:'E-C1',month:D(-30).slice(0,7),amount:42000}];
module.exports={employees,members,ticket_types,course_plans,venues,member_tickets,bookings,ticket_logs,shifts,attendance,notifications,training_logs,purchases,duty_slots,punch_requests,salary_history,coach_exercises:[],workout_plans:[],contracts:[],purchase_applications:[],member_credits:[],expenses:[],invoices:[],ticket_grant_requests:[],training_options:[],salary_templates:[],line_templates:[],member_link_requests:[],leave_settlements:[],leave_settlement_corrections:[],vat_periods:[],change_log:[],staff_applications:[],attendance_presence:[]};

  var fx=JSON.parse(JSON.stringify(module.exports));
  function dd(n){ var t=new Date(Date.now()+8*3600e3); t=new Date(t.toISOString().slice(0,10)+'T04:00:00Z'); return new Date(t.getTime()+n*86400e3).toISOString().slice(0,10); }
  var ME='M-1';
  if(S.sc.zero){ fx.member_tickets.push({id:'TK-1ZERO',member_id:ME,ticket_type_id:'tt_pt',plan_name:'教練課 4 堂',format:'1v1',source:'purchase',purchase_date:dd(-30),start_date:dd(-30),expire_date:dd(60),sessions_total:4,sessions_remaining:0,status:'usable',payment_status:'paid',shared_with:[],created_at:dd(-30)+'T02:00:00Z'});
    [-20,-13,-6].forEach(function(n,i){ fx.bookings.push({id:'BK-Z'+i,date:dd(n),start_time:'11:00',duration:60,coach_id:'E-C1',member_id:ME,ticket_id:'TK-1ZERO',ticket_type_id:'tt_pt',category:'私人教練',format:'1v1',status:'completed',checked_in_at:dd(n)+'T03:00:00Z',member_ids:[],attendance:{},venue_unit:'multi_2'}); fx.ticket_logs.push({id:'TL-Z'+i,ticket_id:'TK-1ZERO',action:'deduct',delta:-1,booking_id:'BK-Z'+i,created_at:dd(n)+'T03:00:00Z'}); });
    fx.bookings.push({id:'BK-Z3',date:dd(3),start_time:'11:00',duration:60,coach_id:'E-C1',member_id:ME,ticket_id:'TK-1ZERO',ticket_type_id:'tt_pt',category:'私人教練',format:'1v1',status:'booked',member_ids:[],attendance:{},venue_unit:'multi_2'});
    fx.ticket_logs.push({id:'TL-Z3',ticket_id:'TK-1ZERO',action:'deduct',delta:-1,booking_id:'BK-Z3',created_at:dd(-1)+'T03:00:00Z'}); }
  if(S.sc.legacy){ fx.member_tickets.push({id:'TK-1OLD',member_id:ME,ticket_type_id:'tt_legacy_x',plan_name:'舊系統課程',source:'import',sessions_total:10,sessions_remaining:4,status:'usable',expire_date:dd(90),shared_with:[]});
    fx.member_tickets.push({id:'TK-1DISC',member_id:ME,ticket_type_id:'tt-discount-old',plan_name:'舊券',source:'lottery',sessions_total:1,sessions_remaining:1,status:'usable',expire_date:dd(30),shared_with:[]}); }
  if(S.sc.groupbuy){ fx.member_tickets.push({id:'TK-1GB',member_id:ME,ticket_type_id:'tt_legacy_gb',plan_name:'舊團購優惠方案',source:'import',sessions_total:10,sessions_remaining:4,status:'usable',expire_date:dd(90),shared_with:[]}); }
  if(S.sc.share){ var t2=fx.member_tickets.filter(function(t){return t.id==='TK-2PT';})[0]; if(t2) t2.shared_with=[ME]; }
  if(S.sc.inst){ var t4=fx.member_tickets.filter(function(t){return t.id==='TK-4PT';})[0]; if(t4) t4.member_id=ME; }
  if(S.sc.full){ [['multi_1','私人教練'],['multi_2','私人教練'],['multi_3','私人教練'],['group_1','小班肌力'],['treadmill_1','自主訓練'],['treadmill_2','自主訓練']].forEach(function(u,i){
    fx.bookings.push({id:'BK-FULL'+i,date:dd(1),start_time:'13:00',duration:60,coach_id:u[1]==='自主訓練'?null:'E-C2',member_id:'M-'+(3+i),category:u[1],status:'booked',member_ids:[],attendance:{},venue_unit:u[0]}); }); }
  /* G3 情境（2026-12-24）：?role=member&g3=N，只改黃小美（M-1）的自主訓練票與預約，全部虛構、只在記憶體。
     1 一般　2 較早到期的未生效票排在已生效票前　3 多批　4 兩批未生效、起日與到期排序相反　5 不限次卡
     6 12 顆圓卡全被已約佔滿但還有點數　7 點數用完、已約的都不能改（已簽到／教練請假）　8 兩批未生效且沒有到期日　9 沒有自主訓練 */
  try{ var _g=String(location.search||'').match(/[?&]g3=(\d)/); var G3=_g?_g[1]:'1'; window.__FAKE_G3=G3;
    var T1=fx.member_tickets.filter(function(t){return t.id==='TK-1SELF';})[0];
    var cp=function(o){ var x=JSON.parse(JSON.stringify(T1)); for(var k in o) x[k]=o[k]; fx.member_tickets.push(x); };
    var dropFut=function(){ fx.bookings=fx.bookings.filter(function(b){ return !(b.category==='自主訓練'&&b.member_id===ME&&b.date>=dd(0)); }); };
    if(G3==='2'){ Object.assign(T1,{plan_name:'自主訓練 8 點',sessions_total:8,sessions_remaining:8}); cp({id:'TK-1SELF-G',plan_name:'自主訓練 3 點（新年加購）',sessions_total:3,sessions_remaining:3,start_date:dd(12),expire_date:dd(19)}); dropFut(); }
    if(G3==='3'){ cp({id:'TK-1SELF-B',plan_name:'自主訓練 5 點（年末加購）',sessions_total:5,sessions_remaining:3,start_date:dd(-10),expire_date:dd(7)}); cp({id:'TK-1SELF-C',plan_name:'自主訓練 10 點（新年方案）',sessions_total:10,sessions_remaining:8,start_date:dd(12),expire_date:dd(100)}); }
    if(G3==='4'){ Object.assign(T1,{plan_name:'自主訓練 8 點（乙）',sessions_total:8,sessions_remaining:8,start_date:dd(12),expire_date:dd(67)}); cp({id:'TK-1SELF-H',plan_name:'自主訓練 3 點（甲）',sessions_total:3,sessions_remaining:3,start_date:dd(17),expire_date:dd(27)}); dropFut(); }
    if(G3==='5'){ Object.assign(T1,{plan_name:'自主訓練 不限次（月卡）',sessions_total:9999,sessions_remaining:9997,start_date:dd(-20),expire_date:dd(10)}); cp({id:'TK-1SELF-F',plan_name:'自主訓練 3 點',sessions_total:3,sessions_remaining:3,start_date:dd(-5),expire_date:dd(50)}); }
    if(G3==='6'){ Object.assign(T1,{sessions_total:30,sessions_remaining:10,expire_date:dd(60)}); var tp=fx.bookings.filter(function(b){return b.category==='自主訓練'&&b.member_id===ME&&b.date===dd(1);})[0];
      for(var i=2;i<12;i++){ var nb=JSON.parse(JSON.stringify(tp)); nb.id='BK-G3F'+i; nb.date=dd(i); nb.start_time='18:00'; fx.bookings.push(nb); } }
    if(G3==='7'){ T1.sessions_remaining=0; fx.bookings.forEach(function(b){ if(b.category==='自主訓練'&&b.member_id===ME){ if(b.date===dd(0)){ b.status='checked_in'; b.checked_in_at=new Date().toISOString(); } if(b.date===dd(1)) b.coach_leave=true; } }); }
    if(G3==='8'){ Object.assign(T1,{plan_name:'自主訓練 3 點（1/10 起）',sessions_total:3,sessions_remaining:3,start_date:dd(17),expire_date:null}); cp({id:'TK-1SELF-J',plan_name:'自主訓練 8 點（1/5 起）',sessions_total:8,sessions_remaining:8,start_date:dd(12),expire_date:null}); dropFut(); }
    if(G3==='9'){ fx.member_tickets=fx.member_tickets.filter(function(t){return t.id!=='TK-1SELF';}); dropFut(); }
  }catch(e){}
  var ROLES={admin:{auth_id:'00000000-0000-0000-0000-0000000000a1',kind:'emp',id:'E-ADMIN'},manager:{auth_id:'00000000-0000-0000-0000-0000000000a2',kind:'emp',id:'E-MGR'},desk:{auth_id:'00000000-0000-0000-0000-0000000000a3',kind:'emp',id:'E-DESK'},coach:{auth_id:'00000000-0000-0000-0000-0000000000a4',kind:'emp',id:'E-C1'},member:{auth_id:'00000000-0000-0000-0000-0000000000b1',kind:'mem',id:'M-1'}};
  window.__FAKE_DB=fx; window.__FAKE_ROLE=ROLES[S.role]||ROLES.member; window.__FAKE_FAIL=!!S.fail;
  window.__FAKE_FAIL_TABLES=S.failSet==='mt'?['bookings','ticket_logs']:['bookings','member_tickets','ticket_logs'];
})();
/* 假 Supabase 用戶端：只在本機驗收用，所有讀寫都留在記憶體，不連任何資料庫 */
(function(){
  const DB = window.__FAKE_DB; const ROLE = window.__FAKE_ROLE; // {auth_id, kind:'emp'|'mem', id}
  const LOG = window.__FAKE_LOG = [];
  const me = ROLE||{};
  const emp = me.kind==='emp' ? (DB.employees||[]).find(e=>e.id===me.id) : null;
  const isAdmin = !!(emp && emp.role==='admin');
  const isDesk = !!(emp && (emp.role==='admin'||emp.role==='front_desk'||(emp.role==='coach'&&emp.is_manager)));
  const isCoach = !!(emp && emp.role==='coach');
  const isStaff = !!emp;
  const memId = me.kind==='mem' ? me.id : null;
  const empId = emp ? emp.id : null;
  function coachSeesMember(mid){ return (DB.bookings||[]).some(b=>b.coach_id===empId && (b.member_id===mid || (b.member_ids||[]).includes(mid))); }
  function myTicketIds(){ return (DB.member_tickets||[]).filter(t=>t.member_id===memId||(t.shared_with||[]).includes(memId)).map(t=>t.id); }
  const RLS = {
    employees: r=> isAdmin || r.auth_id===me.auth_id,
    members: r=> isDesk || r.auth_id===me.auth_id || (isCoach && coachSeesMember(r.id)),
    bookings: r=> isDesk || isCoach || (memId && (r.member_id===memId || r.category==='小班肌力' || (r.member_ids||[]).includes(memId) || r.partner_id===memId || myTicketIds().includes(r.ticket_id))),
    member_tickets: r=> isDesk || isCoach || (memId && (r.member_id===memId || (r.shared_with||[]).includes(memId))),
    ticket_logs: r=> isDesk || isCoach || (memId && myTicketIds().includes(r.ticket_id)),
    shifts: r=> isDesk || r.emp_id===empId,
    attendance: r=> isDesk || r.emp_id===empId,
    purchases: r=> isDesk,
    contracts: r=> isStaff || r.member_id===memId,
    notifications: r=> isDesk || (r.recipient_type==='coach'&&r.recipient_id===empId) || (r.recipient_type==='member'&&r.recipient_id===memId),
    punch_requests: r=> isDesk || r.emp_id===empId,
    salary_history: r=> isAdmin || r.emp_id===empId,
    salary_templates: r=> isAdmin,
    training_logs: r=> isAdmin || r.coach_id===empId || r.member_id===memId,
    expenses: r=> isAdmin,
    invoices: r=> isDesk, vat_periods: r=> isAdmin, leave_settlements: r=> isAdmin || r.emp_id===empId,
    member_credits: r=> isDesk || r.member_id===memId,
    purchase_applications: r=> isDesk || r.member_id===memId,
  };
  const pubTables = ['ticket_types','course_plans','venues','training_options','line_templates','coach_exercises','workout_plans','duty_slots'];
  function visible(table){
    let rows = DB[table]||[];
    /* 正式版非管理員讀去敏檢視 employees_public（2026-11-18 人事權限修補）；這裡用假員工去掉薪資類欄位給員工身分讀（同 G8 點驗包） */
    if(table==='employees_public'){ if(!(DB.employees_public||[]).length) DB.employees_public=(DB.employees||[]).map(function(e){ var o=Object.assign({},e); ['hourly_rate','salary','base_salary','pay','bank_account','id_number','pay_rates'].forEach(function(k){ delete o[k]; }); return o; }); return isStaff ? DB.employees_public : []; }
    const f = RLS[table];
    if(f) return rows.filter(f);
    if(pubTables.includes(table)) return rows;
    if(isStaff) return rows;
    return rows.filter(r=>r.member_id===memId);
  }
  const ALIAS={coaches:'employees'};
  function cmp(a,b){ if(a==null&&b==null) return 0; if(a==null) return -1; if(b==null) return 1; return a<b?-1:a>b?1:0; }
  function parseVal(v){ if(v==='null') return null; if(v==='true') return true; if(v==='false') return false; return v; }
  function test(row, col, op, val){
    const x=row[col];
    switch(op){
      case 'eq': return x!=null && String(x)===String(val);
      case 'neq': return x==null || String(x)!==String(val);
      case 'gt': return x!=null && x>val; case 'gte': return x!=null && x>=val;
      case 'lt': return x!=null && x<val; case 'lte': return x!=null && x<=val;
      case 'is': return val===null||val==='null' ? x==null : x===parseVal(String(val));
      case 'in': { const arr=Array.isArray(val)?val:String(val).replace(/^\(|\)$/g,'').split(','); return arr.map(String).includes(String(x)); }
      case 'like': case 'ilike': { const re=new RegExp('^'+String(val).replace(/[.+?^${}()|[\]\\]/g,'\\$&').replace(/%/g,'.*')+'$', op==='ilike'?'i':''); return x!=null && re.test(String(x)); }
      case 'cs': case 'contains': { if(x==null) return false; let v=val; if(typeof v==='string'){ try{v=JSON.parse(v);}catch(_){ v=v.replace(/^\{|\}$/g,'').split(','); } }
        if(Array.isArray(x)) return (Array.isArray(v)?v:[v]).every(e=>x.map(String).includes(String(e)));
        if(typeof x==='object') return Object.keys(v).every(k=>JSON.stringify(x[k])===JSON.stringify(v[k])); return false; }
      default: LOG.push({warn:'op '+op}); return true;
    }
  }
  function parseOr(s){ // a.eq.x,b.is.null
    return s.split(',').map(p=>{ const m=p.match(/^([^.]+)\.(not\.)?([a-z]+)\.(.*)$/); return m?{col:m[1],not:!!m[2],op:m[3],val:m[4]}:null; }).filter(Boolean);
  }
  class Q {
    constructor(t){ this.t=ALIAS[t]||t; this.f=[]; this.mode='select'; this.ord=[]; this.rng=null; this.lim=null; this.one=null; this.cols='*'; this.cnt=null; this.head=false; this.ret=false; }
    select(c,o){ if(this.mode!=='select') this.ret=true; else { this.cols=c||'*'; if(o&&o.count) this.cnt=o.count; if(o&&o.head) this.head=true; } return this; }
    _f(col,op,val){ this.f.push(r=>test(r,col,op,val)); return this; }
    eq(c,v){return this._f(c,'eq',v)} neq(c,v){return this._f(c,'neq',v)} gt(c,v){return this._f(c,'gt',v)} gte(c,v){return this._f(c,'gte',v)}
    lt(c,v){return this._f(c,'lt',v)} lte(c,v){return this._f(c,'lte',v)} is(c,v){return this._f(c,'is',v)} in(c,v){return this._f(c,'in',v)}
    like(c,v){return this._f(c,'like',v)} ilike(c,v){return this._f(c,'ilike',v)} contains(c,v){return this._f(c,'contains',v)}
    filter(c,op,v){ return this._f(c,op,v); }
    match(o){ Object.keys(o).forEach(k=>this._f(k,'eq',o[k])); return this; }
    not(c,op,v){ this.f.push(r=>!test(r,c,op,v)); return this; }
    or(s){ const cl=parseOr(s); this.f.push(r=>cl.some(c=>{ const t=test(r,c.col,c.op,parseVal(c.val)); return c.not?!t:t; })); return this; }
    order(c,o){ this.ord.push({c,asc:!(o&&o.ascending===false)}); return this; }
    range(a,b){ this.rng=[a,b]; return this; } limit(n){ this.lim=n; return this; }
    single(){ this.one='single'; return this; } maybeSingle(){ this.one='maybe'; return this; }
    abortSignal(){ return this; } returns(){ return this; } csv(){ return this; }
    insert(rows){ this.mode='insert'; this.payload=rows; return this; }
    upsert(rows){ this.mode='upsert'; this.payload=rows; return this; }
    update(p){ this.mode='update'; this.payload=p; return this; }
    delete(){ this.mode='delete'; return this; }
    _run(){
      const t=this.t; DB[t]=DB[t]||[];
      if(this.mode!=='select'){
        LOG.push({write:this.mode, table:t});
        let out=[];
        if(this.mode==='insert'||this.mode==='upsert'){
          const rows=Array.isArray(this.payload)?this.payload:[this.payload];
          rows.forEach(r=>{ const i=DB[t].findIndex(x=>x.id!=null&&x.id===r.id); if(i>=0) DB[t][i]=Object.assign({},DB[t][i],r); else DB[t].push(Object.assign({},r)); out.push(r); });
        } else if(this.mode==='update'){
          DB[t].forEach((r,i)=>{ if(this.f.every(fn=>fn(r))){ DB[t][i]=Object.assign({},r,this.payload); out.push(DB[t][i]); } });
        } else { const keep=[]; DB[t].forEach(r=>{ if(this.f.every(fn=>fn(r))) out.push(r); else keep.push(r); }); DB[t]=keep; }
        let data=this.ret?out:null; if(this.one&&data) data=data[0]||null;
        return {data,error:null,status:201};
      }
      if(window.__FAKE_FAIL && (window.__FAKE_FAIL_TABLES||['bookings','member_tickets','ticket_logs']).includes(t)) return {data:null,error:{message:'TypeError: Failed to fetch',code:''}};
      let rows=visible(t).filter(r=>this.f.every(fn=>fn(r)));
      const count=rows.length;
      this.ord.forEach(()=>{}); if(this.ord.length){ rows=rows.slice().sort((a,b)=>{ for(const o of this.ord){ const c=cmp(a[o.c],b[o.c]); if(c) return o.asc?c:-c; } return 0; }); }
      if(this.rng) rows=rows.slice(this.rng[0], this.rng[1]+1);
      if(this.lim!=null) rows=rows.slice(0,this.lim);
      if(this.cols && this.cols!=='*'){ const cs=this.cols.split(',').map(s=>s.trim().split(':').pop()).filter(Boolean); rows=rows.map(r=>{ const o={}; cs.forEach(c=>{ o[c]=r[c]; }); return o; }); }
      else rows=rows.map(r=>JSON.parse(JSON.stringify(r)));
      if(this.head) return {data:null,count,error:null};
      if(this.one){ if(this.one==='single'&&rows.length!==1) return {data:null,error:{message:'JSON object requested, multiple (or no) rows returned',code:'PGRST116'}}; return {data:rows[0]||null,error:null}; }
      return {data:rows,count:this.cnt?count:null,error:null};
    }
    then(res,rej){ return new Promise(r=>setTimeout(()=>r(this._run()),5)).then(res,rej); }
    catch(f){ return this.then(null,f); }
  }
  function rpc(name,args){
    LOG.push({rpc:name,args});
    const ok=d=>({data:d,error:null});
    switch(name){
      case 'fn_change_sig': return ok('sig-1');
      case 'fn_change_tick': return ok(1);
      case 'fn_coach_directory': return ok((DB.employees||[]).filter(e=>e.status!=='inactive').map(e=>({id:e.id,name:e.name,nickname:e.nickname,role:e.role,status:e.status,can_teach:e.can_teach,is_manager:e.is_manager,avatar_url:null})));
      case 'fn_member_names': return ok(isCoach?(DB.members||[]).map(m=>({id:m.id,name:m.name})):[]);
      case 'fn_partner_names': return ok([]);
      case 'fn_booking_occupancy': return ok((DB.bookings||[]).filter(b=>b.date===args.p_date&&b.status!=='cancelled').map(b=>({id:b.id,date:b.date,start_time:b.start_time,duration:b.duration,category:b.category,status:b.status,venue_unit:b.venue_unit,coach_id:b.coach_id,member_id:b.member_id===memId?b.member_id:null,sibling_of:b.sibling_of,ticket_type_id:b.ticket_type_id,format:b.format})));
      case 'fn_home_course_log_day': return ok([]);
      case 'hr08_my_status': return ok({work_blocked:false,active:true,status:'active'});
      case 'hr08_my_profile': return ok({});
      case 'fn_table_sigs': return {data:null,error:{message:'fake: no sigs'}};
      default:
        LOG.push({unknownRpc:name});
        return {data:null,error:{message:'（本機假資料環境不執行 '+name+'）'}};
    }
  }
  function thenable(v){ const p=new Promise(r=>setTimeout(()=>r(v),5)); return p; }
  const session = me.auth_id ? {access_token:'fake',user:{id:me.auth_id,email:'fake@local'}} : null;
  const client = {
    from:t=>new Q(t),
    rpc:(n,a)=>{ const p=thenable(rpc(n,a||{})); p.abortSignal=()=>p; p.single=()=>p; p.maybeSingle=()=>p; return p; },
    auth:{ getSession:()=>thenable({data:{session},error:null}), getUser:()=>thenable({data:{user:session&&session.user},error:null}),
      onAuthStateChange:()=>({data:{subscription:{unsubscribe(){}}}}), signOut:()=>{ LOG.push({signOut:1}); return thenable({error:null}); },
      signInWithPassword:()=>thenable({data:null,error:{message:'fake'}}), signUp:()=>thenable({data:null,error:{message:'fake'}}), updateUser:()=>thenable({data:{},error:null}), refreshSession:()=>thenable({data:{session},error:null}) },
    functions:{ invoke:(n)=>{ LOG.push({fn:n}); return thenable({data:null,error:{message:'fake fn'}}); } },
    storage:{ from:()=>({ upload:()=>thenable({data:null,error:{message:'fake'}}), getPublicUrl:p=>({data:{publicUrl:''}}) }) },
    channel:()=>{ const c={on:()=>c,subscribe:()=>c,unsubscribe:()=>{}}; return c; }, removeChannel:()=>{},
  };
  window.supabase = { createClient: ()=>client };
  window.QRCode = function(el,o){ if(el&&el.appendChild){ const d=document.createElement('div'); d.textContent='[QR]'; d.style.cssText='width:160px;height:160px;background:#ddd;display:flex;align-items:center;justify-content:center'; el.appendChild(d);} }; window.QRCode.CorrectLevel={H:2,M:0,L:1,Q:3};
  window.liff = { init:()=>Promise.resolve(), isLoggedIn:()=>false, isInClient:()=>false, getOS:()=>'web', login(){}, getProfile:()=>Promise.resolve({}) };
})();

/* ── 假資料測試版的控制列與防連線（PR #9 真機點驗用，2026-12-22）──
   ・所有資料都在這支檔案裡（虛構），存在記憶體；重新整理就回到原樣，不會寫到任何地方。
   ・fetch／XHR／WebSocket／sendBeacon：同一台電腦（同源）以外一律擋下並計數（字型用的 CSS 連結不經過這裡）。
   ・底部紅條：角色、情境、模擬讀不到資料，可即時切換。 */
(function(){
  var S=window.__FAKE_SET, blocked=0;
  function sameOrigin(u){ try{ return new URL(String(u&&u.url||u),location.href).origin===location.origin; }catch(e){ return false; } }
  var rf=window.fetch&&window.fetch.bind(window);
  window.fetch=function(i,o){ if(!sameOrigin(i)){ blocked++; try{ console.warn('假資料測試版擋下外連：',String(i&&i.url||i)); }catch(e){} paint(); return Promise.reject(new Error('FAKE_ONLY: 假資料測試版不連外部網址')); } return rf(i,o); };
  var X=window.XMLHttpRequest; if(X){ var xo=X.prototype.open,xs=X.prototype.send;
    X.prototype.open=function(m,u){ this.__fk=sameOrigin(u); return xo.apply(this,arguments); };
    X.prototype.send=function(){ if(!this.__fk){ blocked++; paint(); throw new Error('FAKE_ONLY'); } return xs.apply(this,arguments); }; }
  if(navigator.sendBeacon){ navigator.sendBeacon=function(){ blocked++; return false; }; }
  window.WebSocket=function(){ blocked++; throw new Error('FAKE_ONLY'); };
  var ROLE_LB={admin:'管理員',manager:'主管',desk:'櫃檯',coach:'教練',member:'會員'};
  var SC_LB={zero:'剩0堂已約',legacy:'舊票待核對',groupbuy:'舊團購方案',share:'共享票',full:'12/23場地全滿',inst:'分期票'};
  var bar=null, pane=null;
  function save(){ try{ localStorage.setItem('yugymFake',JSON.stringify(S)); }catch(e){} }
  function paint(){ if(!bar) return;
    bar.querySelector('.fk-t').textContent='假資料測試版・不連任何資料庫・'+ROLE_LB[S.role]+(window.__FAKE_G3?'・G3 情境 '+window.__FAKE_G3:'')+(window.__FAKE_FAIL?'・讀不到資料：開':'')+'・'+(typeof APP_VERSION_LABEL!=='undefined'?APP_VERSION_LABEL:'')+'・擋下外連 '+blocked; }
  function btn(t,fn,on){ var b=document.createElement('button'); b.type='button'; b.textContent=t;
    b.style.cssText='min-height:44px;margin:4px;padding:0 12px;border-radius:10px;border:1px solid #7f1d1d;font:600 15px sans-serif;'+(on?'background:#7f1d1d;color:#fff;':'background:#fff;color:#7f1d1d;');
    b.onclick=fn; return b; }
  function openPane(){ if(pane){ pane.remove(); pane=null; return; }
    pane=document.createElement('div');
    pane.style.cssText='position:fixed;left:0;right:0;bottom:0;z-index:2147483646;background:#fff7f6;border-top:2px solid #b5372e;padding:8px 8px calc(8px + env(safe-area-inset-bottom));max-height:70vh;overflow:auto;font:14px sans-serif;color:#3b0d0d;';
    function sec(t){ var d=document.createElement('div'); d.textContent=t; d.style.cssText='font-weight:700;margin:6px 4px 0;'; pane.appendChild(d); }
    sec('快速場景（會重新整理）');
    [['1','① 會員：剩 0 堂、最後一堂已約'],['2','② 教練：讀不到資料→重試'],['3','③ 櫃檯：搜尋黃小美（舊票待核對）'],['4','④ 會員：明天 13:00 場地全滿'],['5','⑤ 會員：分期票']].forEach(function(x){
      pane.appendChild(btn(x[1],function(){ var u=location.pathname+'?scene='+x[0]; location.href=u; },S.scene===x[0])); });
    sec('角色（會重新整理）');
    Object.keys(ROLE_LB).forEach(function(k){ pane.appendChild(btn(ROLE_LB[k],function(){ S.role=k; save(); location.reload(); },S.role===k)); });
    sec('情境（加進假資料，會重新整理）');
    Object.keys(SC_LB).forEach(function(k){ pane.appendChild(btn(SC_LB[k],function(){ S.sc[k]=!S.sc[k]; save(); location.reload(); },!!S.sc[k])); });
    sec('模擬讀不到資料（即時，不用重新整理）');
    pane.appendChild(btn(window.__FAKE_FAIL?'讀不到：開（點一下關）':'讀不到：關（點一下開）',function(){ window.__FAKE_FAIL=!window.__FAKE_FAIL; S.fail=window.__FAKE_FAIL; save(); paint(); pane.remove(); pane=null; openPane(); },!!window.__FAKE_FAIL));
    pane.appendChild(btn(S.failSet==='mt'?'範圍：預約＋扣堂紀錄（我的票券用）':'範圍：預約＋票券＋扣堂紀錄',function(){ S.failSet=S.failSet==='mt'?'all':'mt'; window.__FAKE_FAIL_TABLES=S.failSet==='mt'?['bookings','ticket_logs']:['bookings','member_tickets','ticket_logs']; save(); pane.remove(); pane=null; openPane(); },false));
    sec('其他');
    pane.appendChild(btn('關閉',function(){ pane.remove(); pane=null; var tt=bar&&bar.querySelector('.fk-t'); if(tt) tt.style.display='none'; },false));
    pane.appendChild(btn('全部重設',function(){ try{ localStorage.removeItem('yugymFake'); }catch(e){} location.reload(); },false));
    document.body.appendChild(pane); }
  document.addEventListener('DOMContentLoaded',function(){
    /* 紅框＋右側浮動鈕（不擠版面）：四周 4px 紅框一直都在＝這是假資料測試版；點右側紅鈕看狀態、切換 */
    var fr=document.createElement('div');
    fr.style.cssText='position:fixed;inset:0;z-index:2147483645;pointer-events:none;box-shadow:inset 0 0 0 4px #b5372e;';
    document.body.appendChild(fr);
    bar=document.createElement('div');
    bar.id='fake-bar';
    bar.style.cssText='position:fixed;right:6px;top:42%;z-index:2147483647;display:flex;flex-direction:column;align-items:flex-end;gap:4px;';
    var t=document.createElement('span'); t.className='fk-t';
    t.style.cssText='display:none;max-width:70vw;background:#b5372e;color:#fff;font:600 12px/1.4 sans-serif;padding:6px 8px;border-radius:8px;';
    bar.appendChild(t);
    var b=document.createElement('button'); b.type='button'; b.textContent='假資料'; b.setAttribute('aria-label','假資料測試版設定（可上下拖曳）');
    b.style.cssText='width:48px;height:48px;border-radius:50%;border:0;background:#b5372e;color:#fff;font:700 12px sans-serif;box-shadow:0 2px 8px rgba(0,0,0,.25);opacity:.85;touch-action:none;';
    /* 圓鈕可上下拖曳（Dot 15:21：浮鈕偶爾蓋住效期與時段）；移動超過 6px 算拖曳、不開面板；位置記住 */
    var drag=null, moved=false;
    try{ var top0=sessionStorage.getItem('yugymFakeBtnTop'); if(top0) bar.style.top=top0; }catch(e){}
    b.addEventListener('pointerdown',function(e){ drag={y:e.clientY,top:bar.getBoundingClientRect().top}; moved=false; try{ b.setPointerCapture(e.pointerId); }catch(_){} });
    b.addEventListener('pointermove',function(e){ if(!drag) return; var dy=e.clientY-drag.y; if(Math.abs(dy)>6) moved=true; if(!moved) return;
      var nt=Math.max(8,Math.min(window.innerHeight-60,drag.top+dy)); bar.style.top=nt+'px'; });
    b.addEventListener('pointerup',function(){ if(drag&&moved){ try{ sessionStorage.setItem('yugymFakeBtnTop',bar.style.top); }catch(e){} } drag=null; });
    b.onclick=function(e){ if(moved){ moved=false; e.preventDefault(); return; } t.style.display=pane?'none':'block'; openPane(); };
    bar.appendChild(b);
    document.body.appendChild(bar); paint(); setInterval(paint,2000);
    if(window.__FAKE_SCENE) runScene(window.__FAKE_SCENE);
    else if(!sessionStorage.getItem('yugymFakeHello')){ try{ sessionStorage.setItem('yugymFakeHello','1'); }catch(e){} t.style.display='block'; openPane(); }
  });

  /* 場景說明（Dot 15:21：提示會蓋到效期與時段 → 可收合）：點一下收成左下角小標「假資料・說明」，再點一下展開；8 秒後自動收合 */
  var _note=null;
  function note(msg){ if(_note) _note.remove();
    var n=_note=document.createElement('div'); n.setAttribute('role','status');
    var txt=document.createElement('span'); txt.textContent=msg;
    var x=document.createElement('span'); x.textContent='  ✕ 收合'; x.style.cssText='opacity:.8;font-weight:700;white-space:nowrap;';
    n.appendChild(txt); n.appendChild(x);
    var full='position:fixed;left:12px;right:70px;bottom:calc(84px + env(safe-area-inset-bottom));z-index:2147483646;background:#7f1d1d;color:#fff;font:600 14px/1.5 sans-serif;padding:10px 12px;border-radius:10px;box-shadow:0 2px 8px rgba(0,0,0,.25);cursor:pointer;';
    var mini='position:fixed;left:8px;bottom:calc(84px + env(safe-area-inset-bottom));z-index:2147483646;background:#7f1d1d;color:#fff;font:700 12px/1 sans-serif;padding:0 12px;min-height:32px;display:flex;align-items:center;border-radius:16px;opacity:.85;cursor:pointer;';
    var open=true; function set(o){ open=o; n.style.cssText=o?full:mini; txt.style.display=o?'':'none'; x.textContent=o?'  ✕ 收合':'假資料・說明'; }
    n.onclick=function(){ set(!open); }; set(true); document.body.appendChild(n);
    setTimeout(function(){ if(open) set(false); },8000); }
  function whenReady(fn,tries){ tries=tries||0;
    var ok=typeof navTo==='function' && document.getElementById('app-screen') && (document.getElementById('app-screen').innerText||'').length>20;
    if(ok) return setTimeout(fn,600); if(tries>60) return; setTimeout(function(){ whenReady(fn,tries+1); },250); }
  function closeWhatsNew(){ var b=[].slice.call(document.querySelectorAll('.modal-bg button')).filter(function(x){ return /知道了/.test(x.textContent); }); b.forEach(function(x){ try{ x.click(); }catch(e){} }); }
  function dd1(){ var t=new Date(Date.now()+8*3600e3+86400e3); return t.toISOString().slice(0,10); }
  function runScene(n){ whenReady(function(){ closeWhatsNew(); setTimeout(closeWhatsNew,800);
    if(n==='1'){ navTo('mem_tickets'); note('場景①：「教練課 4 堂」剩 0 堂、最後一堂已約 → 應留在有效票，上方寫持有張數'); }
    else if(n==='2'){ try{ if(typeof dbCacheClear==='function') dbCacheClear(['bookings','member_tickets','ticket_logs']); }catch(e){} try{ navTo(CUR_PAGE); }catch(e){}
      note('場景②：資料讀不到 → 應看到「載入失敗，請重試」卡。幾秒後假裝網路恢復，請按「重試」'); 
      var k=0, iv=setInterval(function(){ k++; if(document.querySelector('.load-fail')||k>40){ clearInterval(iv); setTimeout(function(){ window.__FAKE_FAIL=false; S.fail=false; save(); paint(); note('網路已恢復（假的），請按「重試」'); },3000); } },250); }
    else if(n==='3'){ navTo('member_search'); setTimeout(function(){ var i=[].slice.call(document.querySelectorAll('#app-screen input')).filter(function(x){ return x.offsetParent; })[0];
        if(i){ i.value='黃小美'; i.dispatchEvent(new Event('input',{bubbles:true})); } note('場景③：應寫「教練課 8 · 團課 5 · 自主訓練 6 · 待核對 8」，折抵券不算'); },900); }
    else if(n==='4'){ if(typeof memh2SelfSlots==='function') memh2SelfSlots(dd1()); note('場景④：明天 13:00 三個場地全滿 → 12:30、13:00、13:30 寫「已額滿」；09:30–10:30 自己有課寫「你這時有課」'); }
    else if(n==='5'){ navTo('mem_tickets'); note('場景⑤：分期票的圓點、🔒 未解鎖格與正式版相同'); }
  }); }
})();
