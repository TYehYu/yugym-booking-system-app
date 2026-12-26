/* 頂欄字標＝登入頁那組（草寫 Training 壓在 YUGYM 上方；2026-08-22 使用者指示） */
const fs=require('fs');
const s=fs.readFileSync(__dirname+'/../index.html','utf8');
let pass=0, fail=0;
const t=(n,ok)=>{ ok?pass++:fail++; console.log((ok?'  ok  ':'  FAIL')+'  '+n); };

t('頂欄改用 肌字章／YUGYM／有肌訓練 三段結構（2026-12-20 跟官網統一）',
  /<span class="tb-mark"><span class="tb-seal" aria-hidden="true">肌<\/span><span class="tb-lgm"><span class="tb-lgm-en">YUGYM<\/span><\/span><span class="tb-lgm-zh">有肌訓練<\/span><\/span>/.test(s));
t('舊的行內色碼版本已移除', !/<span style="color:var\(--gold\);">YUGYM<\/span>/.test(s));
t('草寫 Training 與 Yellowtail 已全部移除（含字型請求）',
  !/tb-lgm-script|lgm-script|lgm-word/.test(s) && !/family=Yellowtail/.test(s));
t('字章是圓框、跟著字色（currentColor），尺寸用 em 跟著 .tb-mark 走',
  /\.topbar \.tb-seal\{[^}]*width:2\.2em;height:2\.2em;border:1\.2px solid currentColor;border-radius:50%;/.test(s));
t('YUGYM 用已載入的 Cormorant Garamond、寬字距（官網字標）',
  /\.topbar \.tb-lgm-en\{display:block;font-family:"Cormorant Garamond"[^}]*letter-spacing:\.26em;/.test(s));
t('夜間／Ink 的金色覆寫一併換成字章（不然字章會沒跟著變色）',
  /:is\(\.tb-seal,\.tb-lgm-en\)\{color:var\(--gold\);\}/.test(s) && /:is\(\.tb-seal,\.tb-lgm-en\)\{color:#A98A55 !important;\}/.test(s));
t('★ 「肌」直接在字章裡、沒有內層 span（不然會被 .tb-mark span 染成別的顏色）',
  !/class="tb-seal-ch"/.test(s));
t('★ 有肌訓練仍是 .tb-mark 的最後一個子元素（:last-child 副標規則靠它）',
  /<span class="tb-lgm-zh">有肌訓練<\/span><\/span>\s*<span class="tb-ver"/.test(s));
t('.tb-mark 改 inline-flex 靠底對齊', /\.topbar \.tb-mark\{display:inline-flex;align-items:flex-end/.test(s));
t('手機那條也從 baseline 改 flex-end（否則有肌訓練會被拉到最上面）',
  /\.topbar \.tb-mark\{display:flex;align-items:flex-end;gap:7px;white-space:nowrap;\}/.test(s));
/* ⚠⚠ 計數型斷言一定要先剝掉註解再數（2026-09-16 踩到）——
   有人在註解裡引用這個選擇器說明「手機版靠這條把中文副標蓋回來」，
   數量就從 6 變 7，看起來像多了一條規則，其實程式碼一條都沒多。
   反面斷言（某某已移除）與這種正面計數，都會被自己寫的說明汙染。 */
const cssOnly=s.replace(/\/\*[\s\S]*?\*\//g,'');
t('★ 既有的 :last-child 規則改成直接子代（否則 YUGYM 會被當成副標縮小／變色）',
  !/\.tb-mark span:last-child/.test(cssOnly) && (cssOnly.match(/\.tb-mark>span:last-child/g)||[]).length===6);

/* 靜態 HTML 區不可以用 JS 模板字串的註解（0822 踩過：整串被印在畫面上） */
const html=s.replace(/<script[\s\S]*?<\/script>/g,'').replace(/<!--[\s\S]*?-->/g,'');
t('★ 靜態 HTML 沒有殘留 ${...}', !/\$\{/.test(html));

console.log(`\n${pass} passed, ${fail} failed`);
process.exit(fail?1:0);
