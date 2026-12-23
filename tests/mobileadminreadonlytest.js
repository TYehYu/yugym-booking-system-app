// 管理端唯讀呈現（手機三端改版清單 §5）：會員搜尋剩幾堂／電話字級、員工卡左色條、櫃檯方案說明
const fs=require('fs');
const src=fs.readFileSync(process.env.HOME+'/Projects/yugym-booking-system-app/index.html','utf8');
let pass=0,fail=0; const ok=(n,c)=>{ if(c){pass++;console.log('  ✓ '+n);} else {fail++;console.log('  ✗ '+n);} };
/* 整合版（含 #9）：#9 把會員搜尋改成 _seg（多了自主訓練、運動按摩、待核對），
   手機新版照同一組項目只放大數字；桌機走 #9 那一行。 */
ok('會員搜尋（整合 #9）：只在手機新版換寫法，桌機走 #9 的 _seg', /const _v2=\(typeof mobileV2On==='function'&&mobileV2On\(\)\);/.test(src)
  && /: _seg\.map\(x=>`<span style="white-space:nowrap;">\$\{x\}<\/span>`\)\.join\(' · '\)\)/.test(src));
ok('會員搜尋（整合 #9）：項目與 #9 相同、數字照 sumOf', /const _segV2=\[_n\('教練課',s\.pt\), _n\('團課',s\.group\)\];/.test(src) && /if\(s\.self\|\|s\.selfInf\) _segV2\.push/.test(src) && /if\(s\.massage\) _segV2\.push/.test(src) && /if\(s\.makeup\) _segV2\.push/.test(src) && /if\(s\.unknown\) _segV2\.push/.test(src));
ok('會員搜尋：電話縮小、剩幾堂放大（.m-v2）', /\.m-v2 \.msr-v2-ph\{font-size:12\.5px;/.test(src) && /\.m-v2 \.msr-v2-tk b\{font-size:22px;/.test(src));
ok('員工卡：左色條顏色照 sh-rk0～4（與圖例同一組）', ['#245b46','#f3dfae','#dbe7f7','#ece9e2'].every((c,i)=>new RegExp(`\\.m-v2 \\.staff-v2 \\.sh-row:has\\(\\.sh-avatar\\.sh-rk${[0,1,3,4][i]}\\)\\{border-left-color:${c};\\}`).test(src)) && /\.m-v2 \.staff-v2 \.sh-row:has\(\.sh-avatar\)\{border-left:6px solid #e6eee8;\}/.test(src));
ok('員工卡：色塊只在手機新版藏起來，名單本身不動', /\.m-v2 \.staff-v2 \.sh-row \.sh-avatar\{display:none;\}/.test(src) && /<span class="sh-avatar sh-rk\$\{staffHubRank\(e,month\)\}"/.test(src));
ok('櫃檯票券方案：只在手機新版多一句，原本的標題與列表照舊', /const _fdNote=\(typeof mobileV2On==='function'&&mobileV2On\(\)\)\?`<div class="fdp-v2-note">要改方案請找業主<\/div>`:'';/.test(src) && /C\.innerHTML=head\('TICKETS','票券方案','目前上架方案一覽（唯讀）'\)\+_fdNote\+rows;/.test(src));
ok('沒有新增讀寫', !/_fdNote[^\n]*(dbGet|dbPut|sb\.)/.test(src));
console.log(`\n  ${pass} 過 / ${fail} 失敗`); process.exit(fail?1:0);
