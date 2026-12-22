// 手機點擊範圍與小字（2026-12-22，手機端驗收第四批）：靜態檢查
// 1) 新樣式全部掛在手機新版底下（#app-screen.m-v2 或 html:has(#app-screen.m-v2)），桌機、iPad 不受影響
// 2) 規則內容：頂欄圖示 44、按鈕 44、底欄字 12、週列箭頭點擊範圍 44、資料面板 44／12
// 3) 自主訓練圓圈最小 56 只在 mobileV2On 時生效，桌機與 iPad 維持 44
const fs=require('fs'), path=require('path');
const src=fs.readFileSync(path.join(process.env.HOME,'Projects/yugym-booking-system-app/index.html'),'utf8');
let pass=0, fail=0; const ok=(c,m)=>{ if(c){pass++;} else {fail++; console.log('FAIL',m);} };
const m=src.match(/<style id="m-v2-tap-style">([\s\S]*?)<\/style>/);
ok(!!m,'style block exists');
const css=(m?m[1]:'').replace(/\/\*[\s\S]*?\*\//g,'');
const rules=[...css.matchAll(/([^{}]+)\{([^{}]*)\}/g)];
ok(rules.length>=40,'enough rules ('+rules.length+')');
let scoped=true;
const splitTop=str=>{ const out=[]; let d=0,cur=''; for(const ch of str){ if(ch==='('||ch==='[') d++; if(ch===')'||ch===']') d--; if(ch===','&&d===0){ out.push(cur); cur=''; } else cur+=ch; } out.push(cur); return out; };
rules.forEach(r=>splitTop(r[1]).map(x=>x.trim()).filter(Boolean).forEach(sel=>{
  if(!(sel.startsWith('#app-screen.m-v2 ')||sel.startsWith('html:has(#app-screen.m-v2) '))){ scoped=false; console.log('  unscoped:',sel); }
}));
ok(scoped,'every selector is under the phone-only scope');
const has=(selPart,decl)=>rules.some(r=>r[1].includes(selPart)&&r[2].replace(/\s/g,'').includes(decl));
ok(has('.tb-right .rf-btn','width:44px')&&has('.tb-right .rf-btn','height:44px'),'topbar icon buttons 44');
ok(has('.tb-bulb','width:44px'),'butler bulb 44');
ok(has('.bn-lb','font-size:12px'),'bottom nav label 12');
ok(has('.btn,','min-height:44px'),'buttons 44 high');
ok(has('.navbar-row .nav-item','min-height:44px'),'desk top tabs 44');
ok(has('.a2-wnav::before','width:44px'),'week arrows hit area 44');
ok(has('.a2-wnav:first-child::before','right:0')&&has('.a2-wnav:last-child::before','left:0'),'arrow hit area grows outward only');
ok(has('.memh2-mon-nav::before','width:44px')&&has('.memh2-mon-nav::before','height:44px'),'member month arrows hit area 44');
ok(has('.a2-chiprail .admh-chip','min-height:44px')&&has('.a2-chiprail .admh-chip','white-space:nowrap'),'admin coach filter 44 and no wrap');
ok(has('.dashctl-t','min-width:44px')&&has('.dash-pg','min-width:44px'),'report controls 44');
ok(has('.cag-preopen','min-height:44px'),'calendar pre-open row 44');
ok(has('.pp-sheet-x','min-width:44px'),'detail sheet close 44');
ok(has('.pp-rectab','min-height:44px')&&has('.tkf-btn','min-height:44px'),'detail sheet tabs 44');
ok(has('.mh2-sbc span','max(12px'),'self-training dates at least 12px');
ok(!rules.some(r=>/\.mtk(?![-\w])/.test(r[1])),'ticket dots keep their size (would overflow the 35px circle)');
ok(!rules.some(r=>r[1].includes('tb-lgm')),'logo wordmark untouched');
ok(has(':is(#modal-bg,#qb-sheet,#tl-sheet) .ms-close','min-width:44px'),'popup close 44');
ok(has(':is(#modal-bg,#qb-sheet,#tl-sheet) select','min-height:44px'),'popup selects/inputs 44 (punch time)');
// 自主訓練圓圈
const fit=src.slice(src.indexOf('function memSelfBarFit(){'),src.indexOf('function memSelfBarFit(){')+2500);
ok(/const _sbMin=\(typeof mobileV2On==='function'&&mobileV2On\(\)\)\?56:44;/.test(fit),'self bar min 56 on phones only');
ok(/Math\.max\(_sbMin, Math\.min\(84,/.test(fit),'self bar still capped at 84');
// 字級規則沒有比 12 小的
const tiny=rules.filter(r=>{ const f=r[2].match(/font-size:\s*([\d.]+)px/); return f && +f[1]<12 && !r[1].includes('::after'); });
ok(tiny.length===0,'no new text below 12px'); tiny.forEach(r=>console.log('  tiny:',r[1].trim()));
console.log(`mobiletapsweeptest: ${pass} passed, ${fail} failed`);
process.exit(fail?1:0);
