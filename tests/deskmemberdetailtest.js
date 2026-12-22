/* 2026-12-22 手機驗收 低14：櫃檯手機搜尋會員，點卡片開會員明細；手機櫃檯不放儲值（銷售）。 */
const fs=require('fs');
const src=fs.readFileSync(process.env.HOME+'/Projects/yugym-booking-system-app/index.html','utf8');
let pass=0,fail=0;
const ok=(n,c)=>{ if(c){pass++;console.log('  ✓ '+n);} else {fail++;console.log('  ✗ '+n);} };
const f=src.slice(src.indexOf('async function renderMemQuickResult(){'), src.indexOf('function tkBagToggle('));
ok('搜尋結果卡點了走 openMemberDetail（同各處點會員姓名）', /class="card mq-card" role="button" tabindex="0"[^`]*onclick="openMemberDetail\('\$\{m\.id\}'\)"/.test(f));
ok('鍵盤 Enter／空白鍵也開得了', /onkeydown="if\(event\.key==='Enter'\|\|event\.key===' '\)\{event\.preventDefault\(\);openMemberDetail\('\$\{m\.id\}'\);\}"/.test(f));
ok('卡上寫「看明細 ›」', /看明細 ›/.test(f));
ok('手機櫃檯不放＋儲值；桌機櫃檯、管理員照舊', /\$\{\(isDeskLike\(\) && !\(SESSION\.role==='front_desk' && isMobileLayout\(\)\)\)\?`<button class="btn btn-green btn-sm" style="padding:5px 14px;font-size:12\.5px;" onclick="ppTopUp\('\$\{PP\.id\}'\)">＋ 儲值<\/button>`:''\}/.test(src));
console.log(`\n${pass} 過 / ${fail} 失敗`); process.exit(fail?1:0);
