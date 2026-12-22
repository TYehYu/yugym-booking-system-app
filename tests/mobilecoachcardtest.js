// 教練手機課卡純視覺（手機三端改版清單 §4 expandBkCard）：時間 28／會員 24、取消獨立一列；按鈕與動作不改
const fs=require('fs');
const src=fs.readFileSync(process.env.HOME+'/Projects/yugym-booking-system-app/index.html','utf8');
let pass=0,fail=0; const ok=(n,c)=>{ if(c){pass++;console.log('  ✓ '+n);} else {fail++;console.log('  ✗ '+n);} };
const css=src.split('\n').filter(l=>l.indexOf('#bk-card-pop')>=0 && l.indexOf('html:has(#app-screen.m-v2.role-coach)')===0);
ok('新樣式只有 5 條，全部掛在手機新版的教練／店長底下', css.length===5);
ok('時間 28px', css.some(l=>/ \.ash-right\{font-size:28px;/.test(l)));
ok('會員姓名 24px', css.some(l=>/ \.ash-mname > span:first-child\{font-size:24px;/.test(l)));
ok('按鈕列換行、列距 16px', css.some(l=>/ \.mtp-orbs\{flex-wrap:wrap;row-gap:16px;/.test(l)));
ok('取消獨立一列：只抓 evo-r1 且是 evo-danger 那顆（evo-r1 也當「返回」用）', css.some(l=>/ \.mtp-orbs \.evo-btn\.evo-r1\.evo-danger\{order:9;flex:0 0 100%;width:100%;/.test(l)));
ok('新樣式只改外觀，沒有 display:none／pointer-events／content', !css.some(l=>/display:none|pointer-events|content:/.test(l)));
ok('取消鈕本身照舊：同一支 confirmCancelBooking、同樣的字', /btns \+= evoBtn\('evo-r1','evo-danger',`collapseBkCard\(\);confirmCancelBooking\('\$\{id\}'\)`,'x',isGroup\?'取消整堂團課':\(_uihHomeSource\?'取消預約':'取消'\)\);/.test(src));
ok('「返回」那顆 evo-r1 沒有 evo-danger，不會被拉成一整列', /evoBtn\('evo-r1','',`collapseBkCard\(\)`,'undo','返回'\)/.test(src));
console.log(`\n  ${pass} 過 / ${fail} 失敗`); process.exit(fail?1:0);
