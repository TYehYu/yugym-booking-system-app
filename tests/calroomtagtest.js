/* 手機窄課卡的「教室」標籤（2026-12-09）：沒有教練的教室自主訓練，窄卡（≤62px）也要看得到「教室」。
   根因：教室標籤是一般 .evc-coach，被窄卡規則 display:none；只有跑步機有 .cag-tmtag 例外。 */
const fs=require('fs');const src=fs.readFileSync(require('path').resolve(__dirname,'..')+'/index.html','utf8');
let p=0,f=0;const ok=(n,c)=>{c?p++:f++;console.log((c?'  ✓ ':'  ✗ ')+n);};
ok('教室走 cag-tmtag 版型，窄卡固定寫「教室」兩字', /_rmTag \? `<span class="evc-coach cag-tmtag"[^`]*<span class="cag-tm-ab">教室<\/span>/.test(src));
ok('只限無教練＋非跑步機＋selfVenueLabel==教室', /const _rmTag = \(!_coNm && !_tmN && selfVenueLabel\(b\)==='教室'\) \? 1 : 0;/.test(src));
ok('預留空間 class cag-hastm 也套用於教室；請假卡不套', /\(\(_tmN\|\|_rmTag\)&&!bkIsCoachLeave\(b\)\)\?' cag-hastm'/.test(src));
ok('跑步機「跑N」與教練標籤原邏輯保留', /<span class="cag-tm-ab">跑\$\{_tmN\}<\/span>/.test(src) && /cag-cotag/.test(src));
console.log(p+' 通過 / '+f+' 失敗');process.exit(f?1:0);
