/* 2026-12-22 教練手機新版：底部分頁 首頁／行事曆／訓練紀錄／報表，與兩個新分頁（只讀）。從 index.html 抽原始碼實跑／檢查。 */
const fs=require('fs'), vm=require('vm');
const src=fs.readFileSync(process.env.HOME+'/Projects/yugym-booking-system-app/index.html','utf8');
let pass=0,fail=0;
const ok=(n,c,x)=>{ if(c){pass++;console.log('  ✓ '+n);} else {fail++;console.log('  ✗ '+n+(x!==undefined?'  → '+JSON.stringify(x):''));} };
const g=(a,b)=>{ const i=src.indexOf(a); return src.slice(i, src.indexOf(b,i)+b.length); };
console.log('① 底部分頁');
const navSrc=g('const COACH_BOTTOM_NAV_V2=[','\n}\n');
const run=(v2,teach)=>{ const ctx={SESSION:{can_teach:teach}, mobileV2On:()=>v2, COACH_BOTTOM_NAV:[{key:'coach_today'},{key:'coach_plans'},{key:'coach_calendar'}], wpEnabled:()=>true};
  vm.createContext(ctx); vm.runInContext(navSrc.replace('const COACH_BOTTOM_NAV_V2','var COACH_BOTTOM_NAV_V2')+';this.r=coachBottomNavItems().map(n=>n.key);',ctx); return ctx.r; };
ok('手機新版：首頁／行事曆／訓練紀錄／報表', JSON.stringify(run(true,true))==='["coach_today","coach_calendar","coach_log","coach_report"]', run(true,true));
ok('　　不能開課：只剩首頁、報表', JSON.stringify(run(true,false))==='["coach_today","coach_report"]', run(true,false));
ok('不是手機新版（iPad、桌機）：照舊', JSON.stringify(run(false,true))==='["coach_today","coach_plans","coach_calendar"]', run(false,true));
ok('兩顆新圖示', /coach_log:'<svg/.test(src) && /coach_report:'<svg/.test(src));
console.log('\n② 訓練紀錄：列哪些課');
const rowsSrc=g('function coachLogRows(bookings, nowDs, nowHm){','\n}\n');
const ctx={SESSION:{id:'E1'}, ymd:d=>d.toISOString().slice(0,10), parseYmd:s=>new Date(s+'T00:00:00Z'), bkCoachId:b=>b.substitute_coach_id||b.coach_id,
  tlLoggable:b=>!b.self&&!b.group, bkIsCoachLeave:b=>!!b.lv};
vm.createContext(ctx); vm.runInContext(rowsSrc,ctx);
const B=(id,o)=>Object.assign({id,coach_id:'E1',date:'2026-12-20',start_time:'10:00',status:'booked'},o);
const r=ctx.coachLogRows([B('a'),B('b',{date:'2026-12-22',start_time:'09:00'}),B('c',{date:'2026-12-22',start_time:'18:00'}),B('d',{self:1}),B('e',{group:1}),B('f',{trial_name:'張'}),
  B('g',{no_show:true}),B('h',{status:'cancelled'}),B('i',{lv:1}),B('j',{coach_id:'E2'}),B('k',{coach_id:'E2',substitute_coach_id:'E1'}),B('l',{date:'2026-11-01'}),B('m',{sibling_of:'a'})],'2026-12-22','14:00').map(x=>x.id);
ok('只列自己帶（含代課）、已經開始、要記課表的；新的在上', JSON.stringify(r)==='["b","a","k"]', r);
console.log('\n③ 只讀、沒有金額、走原本的函式');
const pg=g('PAGES.coach_log=async function(){','PAGES.coach_attendance=async function(){');
ok('兩頁都沒有寫入（dbPut／sb.from／rpc）', !/dbPut\(|sb\.from|\.rpc\(/.test(pg));
ok('點一列走 openTrainingLog', /onclick="openTrainingLog\('\$\{b\.id\}'\)"/.test(pg));
ok('訓練方案沿用 PAGES.coach_plans', /await PAGES\.coach_plans\(\);/.test(pg));
ok('薪資單走 openSalarySheet（只看自己的，不帶 empId）', /row\('薪資單','這個月的薪資明細','openSalarySheet\(\)'/.test(pg));
ok('出勤、補打卡走原本的頁／函式', /navTo\('coach_attendance'\)/.test(pg) && /openPunchRequest\(\)/.test(pg));
ok('報表頁不碰任何金額欄位、不畫錢號', !/net_pay|total_pay|amount|hourly_rate|pt_rate|group_rate|duty_hourly|salary_history|'\$'|NT\$|元</.test(pg));
ok('特休帳本上線後不自己算剩餘、改去帳本那一頁', /if\(!_ledger\) leaveTx=annualLeaveAccount/.test(pg) && /navTo\('staff_leave_choices'\)/.test(pg));
const css=src.slice(src.indexOf('.m-v2 .mv2home.mv2log-top{'), src.indexOf('.m-v2 .mv2home .mv2rep-foot{'));
const fs12=[...css.matchAll(/font-size:(\d+(?:\.\d+)?)px/g)].map(m=>+m[1]);
ok('新樣式沒有小於 12px 的字', fs12.every(x=>x>=12), fs12);
ok('報表列 ≥44px（52px）', /\.mv2rep-row\{width:100%;min-height:52px;/.test(css));
console.log(`\n${pass} 過 / ${fail} 失敗`); process.exit(fail?1:0);
