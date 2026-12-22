// 管理端唯讀呈現（手機三端改版清單 §5）：會員搜尋剩幾堂／電話字級、員工卡左色條、櫃檯方案說明
const fs=require('fs');
const src=fs.readFileSync(process.env.HOME+'/Projects/yugym-booking-system-app/index.html','utf8');
let pass=0,fail=0; const ok=(n,c)=>{ if(c){pass++;console.log('  ✓ '+n);} else {fail++;console.log('  ✗ '+n);} };
ok('會員搜尋：只在手機新版換寫法，桌機原本那一行還在', /const _v2=\(typeof mobileV2On==='function'&&mobileV2On\(\)\);/.test(src)
  && /: `<span style="color:var\(--green\);font-weight:600;">教練課 \$\{s\.pt\}<\/span> · 團課 \$\{s\.group\} · 補課 \$\{s\.makeup\}`\)/.test(src));
ok('會員搜尋：數字還是 sumOf 的三個欄位', /<span>教練課 <b>\$\{s\.pt\}<\/b><\/span><span>團課 <b>\$\{s\.group\}<\/b><\/span><span>補課 <b>\$\{s\.makeup\}<\/b><\/span>/.test(src));
ok('會員搜尋：電話縮小、剩幾堂放大（.m-v2）', /\.m-v2 \.msr-v2-ph\{font-size:12\.5px;/.test(src) && /\.m-v2 \.msr-v2-tk b\{font-size:22px;/.test(src));
ok('員工卡：左色條顏色照 sh-rk0～4（與圖例同一組）', ['#245b46','#f3dfae','#dbe7f7','#ece9e2'].every((c,i)=>new RegExp(`\\.m-v2 \\.staff-v2 \\.sh-row:has\\(\\.sh-avatar\\.sh-rk${[0,1,3,4][i]}\\)\\{border-left-color:${c};\\}`).test(src)) && /\.m-v2 \.staff-v2 \.sh-row:has\(\.sh-avatar\)\{border-left:6px solid #e6eee8;\}/.test(src));
ok('員工卡：色塊只在手機新版藏起來，名單本身不動', /\.m-v2 \.staff-v2 \.sh-row \.sh-avatar\{display:none;\}/.test(src) && /<span class="sh-avatar sh-rk\$\{staffHubRank\(e,month\)\}"/.test(src));
ok('櫃檯票券方案：只在手機新版多一句，原本的標題與列表照舊', /const _fdNote=\(typeof mobileV2On==='function'&&mobileV2On\(\)\)\?`<div class="fdp-v2-note">要改方案請找業主<\/div>`:'';/.test(src) && /C\.innerHTML=head\('TICKETS','票券方案','目前上架方案一覽（唯讀）'\)\+_fdNote\+rows;/.test(src));
ok('沒有新增讀寫', !/_fdNote[^\n]*(dbGet|dbPut|sb\.)/.test(src));
console.log(`\n  ${pass} 過 / ${fail} 失敗`); process.exit(fail?1:0);
