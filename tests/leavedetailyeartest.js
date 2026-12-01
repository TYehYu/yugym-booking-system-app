'use strict';
// P2-5B 年度回歸：只執行本機函式，不連線、不寫入測試庫。
const fs=require('fs'),vm=require('vm'),assert=require('assert/strict');
const src=fs.readFileSync(require('path').join(__dirname,'../index.html'),'utf8');
function fn(name){
  const m=new RegExp('(?:async )?function '+name+'\\(').exec(src);
  assert(m,name); let depth=0,i=src.indexOf('{',m.index);
  for(;;i++){if(src[i]==='{')depth++;if(src[i]==='}'&&--depth===0)break;}
  return src.slice(m.index,i+1);
}
const retired={id:'retired',name:'測試離職員工',employment_type:'full_time',resign_date:'2026-06-30',al_account_year:2026,al_settled_year:2026,al_carry_hours:0,al_earned_hours:0};
const active={...retired,id:'active',resign_date:null,al_settled_year:null,al_carry_hours:4,al_earned_hours:8};
const snapshot={id:'settlement',emp_id:'retired',year:2026,carry_hours:12,earned_hours:30,used_hours:6,carry_remain:6,earned_remain:30,cashout_hours:36,cashout_amount:8172,carryover_hours:0};
let html='',writes=0,reopened=0;
const c={window:{_leaveYear:2027},TODAY:new Date(2026,10,30),SESSION:{role:'admin'},LEAVE_AL_COLS:['al_account_year','al_settled_year','al_carry_hours','al_earned_hours'],LEAVE_HOURS_PER_DAY:6,
  dbGet:async(_,id)=>id==='retired'?retired:active,dbGetAll:async t=>t==='leave_settlements'?[snapshot]:[],
  normEmp:x=>x,EMP_RULES:{full_time:{label:'正職',leaveApplicable:true}},calcSeniority:()=>null,statutoryAnnualLeave:()=>10,
  annualLeaveAccount:e=>({carry:e.al_carry_hours,earned:e.al_earned_hours,grant:12,used:0,remain:12}),
  leaveCorrBlockHtml:()=>'',escH:x=>x,leaveNewOp:()=> 'offline-op',showModal:x=>html=x,showToast(){},closeModal(){},console,
  leavePendKey:x=>x,leavePendRead:()=>null,document:{getElementById:()=>({style:{}})},
  leaveSendOp:async()=>{writes++;return {ok:true,data:{carry_forward:0,cashout_hours:36}};},
  setTimeout:f=>{f();},openLeaveSettlement:()=>{reopened++;}};
vm.createContext(c);
for(const n of ['resignedInYear','leaveOpenYear','leaveDetailYear','leaveCanViewAccount','leaveAccountView','openLeaveEdit','confirmLeaveSettle'])vm.runInContext(fn(n),c);
(async()=>{
  assert.equal(c.leaveDetailYear(retired),2026);
  assert.equal(c.leaveOpenYear(retired),2027,'既有後端開放年度規則不改');
  await c.openLeaveEdit('retired');
  assert(html.includes('2026 年度')&&html.includes('這個年度已結算（唯讀）')&&html.includes('8,172'));
  assert(!html.includes('id="lv-save"')&&!html.includes('id="lv-earned"'),'離職封存不可出現編輯欄');
  await c.openLeaveEdit('active');
  assert(html.includes('2026 年度')&&html.includes('id="lv-earned"'),'其他在職員工不能誤帶2027');
  c.window._leaveYear=2025;
  assert.equal(c.leaveDetailYear(retired),2025,'保留歷史年度選擇');
  assert.equal(c.leaveDetailYear(active),2025);
  c.window._leaveYear=2027;
  assert.equal(c.leaveDetailYear({...active,al_settled_year:2026}),2027,'在職正常跨年仍開放次年');
  assert.equal(c.leaveDetailYear({...active,al_account_year:null}),2027,'未初始化交由原初始化流程');
  for(const [isResigned,expected] of [[true,2026],[false,2027]]){
    c.window._settleCtx={id:'offline',year:2026,isResigned,earnedRemain:30,disp:'cash',op:'offline-op',hourly:227,basis:{}};
    await c.confirmLeaveSettle();
    assert.equal(c.window._leaveYear,expected);
  }
  assert.equal(writes,2);assert.equal(reopened,2);
  assert(src.includes('yr=leaveDetailYear(e),settledRows='),'員工檔案與明細共用年度選擇');
  console.log('PASS：離職封存、在職帳戶、歷史查閱與結算後年度定向回歸');
})().catch(e=>{console.error(e);process.exitCode=1;});
