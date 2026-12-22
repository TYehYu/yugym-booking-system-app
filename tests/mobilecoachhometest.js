/* 2026-12-22 教練手機首頁新版（m-v2）：照通過的示範畫，只換呈現、不換資料與動作。
   從 index.html 抽出 coachHomeV2 裡的新版那一段檢查接線。畫面實測在 PR 說明（Chromium 假資料）。 */
const fs=require('fs');
const src=fs.readFileSync(process.env.HOME+'/Projects/yugym-booking-system-app/index.html','utf8');
let pass=0,fail=0;
const ok=(n,c,x)=>{ if(c){pass++;console.log('  ✓ '+n);} else {fail++;console.log('  ✗ '+n+(x!==undefined?'  → '+JSON.stringify(x):''));} };
const f0=src.indexOf('async function coachHomeV2(){');
const a=src.indexOf("  if(typeof mobileV2On==='function' && mobileV2On()){", f0);
const b=src.indexOf('  C.innerHTML=`<div class="admh chv2">', f0);
ok('新版那一段在 coachHomeV2 裡、舊版 C.innerHTML 之前', f0>0 && a>f0 && b>a);
const blk=src.slice(a,b);
console.log('① 只在手機新版走');
ok('條件是 mobileV2On()（手機、觸控、短邊 ≤520）', /^  if\(typeof mobileV2On==='function' && mobileV2On\(\)\)\{/.test(blk));
ok('畫完就 return，不再畫舊版', /mv2HomeSwipeInit\(\);\n    return;\n  \}\n$/.test(blk));
console.log('\n② 動作都走原本的函式');
for(const [n,re] of [['點課卡 admhCardTap',/onclick="admhCardTap\(event,'\$\{b\.id\}'\)"/],['課表 openTrainingLog（擋冒泡）',/onclick="event\.stopPropagation\(\);openTrainingLog\('\$\{b\.id\}'\)"/],
  ['今日值班 chv2DutyTap',/onclick="chv2DutyTap\(\)"/],['快速預約 chvQuickSlots',/onclick="chvQuickSlots\('\$\{date\}'\)"/],['換日 ctPickDay',/onclick="ctPickDay\('\$\{ds\}'\)"/],
  ['換週 coachWeekShift',/onclick="coachWeekShift\(-1\)"[\s\S]*onclick="coachWeekShift\(1\)"/],['回今天 ctBackToday',/onclick="ctBackToday\(\)"/]]) ok(n, re.test(blk));
ok('課表鈕跟舊版同一條判準（tlLoggable && tlCanLog && tlOwnsBk）', /const _tlOk=tlLoggable\(b\) && tlCanLog\(\) && tlOwnsBk\(b\);/.test(blk));
ok('沒有新增任何寫入或查詢（sb.from／dbPut／rpc）', !/sb\.from|dbPut\(|\.rpc\(|dbGetAll\(/.test(blk));
ok('快速簽到不在這一版（Dot：要單獨驗）', !/checkInBooking|_checkInBooking|ckbtn/.test(blk));
console.log('\n③ 呈現');
ok('剩 N 堂＝總堂數 − 這堂是第幾堂（沿用舊版「票券 n/總」的算法）', /l3=_tot>=999\?'<b>不限堂數<\/b>':`<b>剩 \$\{Math\.max\(0,_tot-_nth\)\} 堂<\/b>`;/.test(blk)
  && /const _nth=Math\.min\(Math\.max\(1,_ud-_lt\), _tot\|\|_ud\|\|1\);/.test(blk));
ok('團課寫「已簽 x / n 人」（attObj＋grpLiveHeads）', /l3=_n\?`已簽 \$\{_ck\} \/ \$\{_n\} 人`:'';/.test(blk));
ok('免打卡的人顯示「免打卡」，不是按鈕', /`<div class="mv2h-duty off"><span class="lb">今日值班<\/span><span class="pt">免打卡<\/span><\/div>`/.test(blk));
ok('還沒打卡寫「掃碼上班」', /:'掃碼上班';/.test(blk));
ok('名字、時間都有跳脫（escH）', /\$\{_e\(mname\)\}/.test(blk) && /\$\{_e\(b\.start_time\)\}/.test(blk));
console.log('\n④ 樣式只在 .m-v2 .mv2home 底下、規格');
const css=src.slice(src.indexOf('/* ── 教練手機首頁新版（m-v2'), src.indexOf('.m-v2 .mv2home .chv2-score .dcard-title'));
const sels=[...css.matchAll(/^([^\n{]+)\{/gm)].map(m=>m[1].trim()).filter(s=>!s.startsWith('/*'));
ok('每條規則都掛在 .m-v2 .mv2home 底下', sels.length>20 && sels.every(s=>s.split(',').every(x=>x.trim().startsWith('.m-v2 .mv2home'))), sels.filter(s=>!s.startsWith('.m-v2 .mv2home')));
ok('今日值班整條 ≥48px（驗收 中6）', /\.m-v2 \.mv2home \.mv2h-duty\{[^}]*min-height:48px;/.test(css));
ok('課表鈕 ≥44×44', /\.mv2h-tlb\{min-width:44px;min-height:44px;/.test(css));
ok('會員名 20px、時間 23px（照示範）', /\.mv2h-l2\{font-size:20px;/.test(css) && /\.mv2h-tm\{font-size:23px;/.test(css));
const fs12=[...css.matchAll(/font-size:(\d+(?:\.\d+)?)px/g)].map(m=>+m[1]);
ok('沒有小於 12px 的字', fs12.every(x=>x>=12), fs12.filter(x=>x<12));
ok('沒有金色字（金色只做裝飾）', !/color:#B48A56|color:var\(--gold/.test(css));
console.log(`\n${pass} 過 / ${fail} 失敗`); process.exit(fail?1:0);
