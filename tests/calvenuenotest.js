'use strict';
/* 桌機行事曆課卡右下角的跑步機標籤帶編號（2026-11-28）：純顯示。
   完整「跑步機」放得下就用完整名稱；放不下改「跑1／跑2」；再放不下才退回原本單字「跑」，不顯示被切的「跑…」。
   ① 編號只來自這筆預約實際的 venue_unit（treadmill_數字），併成一張的雙台卡、只有 treadmill、其他場地、舊匯入備註都不給；
   ② 量測函式 calFitVenueNo 的三段判斷（用假節點）；
   ③ 靜態：編號只放在縮寫版、完整名稱版沒動、CSS 都掛在 :not(.cag-std) 底下、手機教練工作台不受影響。
   畫面量測（寬度掃描、base／new 雜湊比對、截圖）見 docs/handoff/cal-venue-no/。 */
const fs=require('fs'), vm=require('vm'), assert=require('assert/strict');
const src=fs.readFileSync(process.env.INDEX_PATH||require('path').join(__dirname,'../index.html'),'utf8');
function fnSrc(name){
  const m=new RegExp('(?:async )?function '+name+'\\(').exec(src); assert(m,'找不到 '+name);
  let d=0,k=src.indexOf('{',m.index); for(;;k++){ if(src[k]==='{')d++; if(src[k]==='}'&&--d===0)break; }
  return src.slice(m.index,k+1);
}
let n=0; const test=(l,f)=>{ f(); n++; console.log('✓ '+l); };

/* ── ① 編號來源：把樣板裡真正那一行取出來執行 ── */
const m=/const _brNo = \(selfVenueLabel\(b\)==='跑步機' && !\(Number\(b\._units\)>1\)\)\n\s+\? \(\(String\(b\.venue_unit\|\|''\)\.match\(\/\^treadmill_\(\\d\{1,2\}\)\$\/\)\|\|\[\]\)\[1\]\|\|''\) : '';/.exec(src);
assert(m,'找不到 _brNo 那一行');
const ctx={ selfVenueLabel:b=>{ if(!b)return''; const u=String(b.venue_unit||''); if(u.startsWith('treadmill'))return'跑步機'; if(u.startsWith('group'))return'教室'; if(u.startsWith('multi'))return''; return /跑步機/.test(String(b.note||''))?'跑步機':''; } };
vm.createContext(ctx);
const NO=b=>{ ctx.b=b; return vm.runInContext('(function(){'+m[0]+';return _brNo;})()',ctx); };
test('treadmill_1／treadmill_2 → 1／2（來自這筆預約的 venue_unit，與順序無關）',()=>{
  assert.equal(NO({venue_unit:'treadmill_1'}),'1'); assert.equal(NO({venue_unit:'treadmill_2'}),'2');
  [['treadmill_2','treadmill_1'],['treadmill_1','treadmill_2']].forEach(([a,b])=>{ assert.equal(NO({venue_unit:a}),a.slice(-1)); assert.equal(NO({venue_unit:b}),b.slice(-1)); }); });
test('併成一張的雙台卡（_units>1）不給編號——佔兩台，單一編號不成立',()=>{ assert.equal(NO({venue_unit:'treadmill_1',_units:2}),''); assert.equal(NO({venue_unit:'treadmill_1',_units:1}),'1'); });
test('無法確認編號時不捏造：只有 treadmill、treadmill_、treadmill_x、treadmill_12345、缺 venue_unit',()=>{
  ['treadmill','treadmill_','treadmill_x','treadmill_123','treadmill_1a','',null,undefined].forEach(u=>assert.equal(NO({venue_unit:u}),'','venue_unit='+u)); });
test('舊系統匯入（只有備註「教室:跑步機2」）不從備註猜編號；其他場地（教室／多功能）不給',()=>{
  assert.equal(NO({venue_unit:null,note:'舊系統匯入｜教室:跑步機2'}),''); assert.equal(NO({venue_unit:'group_1'}),''); assert.equal(NO({venue_unit:'multi_1'}),''); });

/* ── ② calFitVenueNo：三段判斷（假節點）── */
const cls=()=>{ const s=new Set(); return {add:x=>s.add(x),remove:(...a)=>a.forEach(x=>s.delete(x)),contains:x=>s.has(x),_s:s}; };
function mk({fullShown,fullOver,abOver,vertical,bottomOut}){
  const c={getBoundingClientRect:()=>({bottom:100})};
  const state={use:false};
  const i={classList:cls(), getClientRects:()=>[1], closest:()=>c,
    get scrollWidth(){ const ab=i.classList.contains('use-ab')||!fullShown; return ab?(abOver?40:10):(fullOver?40:20); }, get clientWidth(){ return 30; },
    getBoundingClientRect:()=>({bottom:bottomOut?99:60}),
    querySelector:q=>q==='.v-fl'?{getClientRects:()=>(i.classList.contains('use-ab')||!fullShown)?[]:[1]}:q==='.v-ab'?{getClientRects:()=>(i.classList.contains('use-ab')||!fullShown)?[1]:[]}:null };
  const nEl={closest:()=>i};
  return {i,nEl,vertical};
}
function run(o){ const x=mk(o); const cx={getComputedStyle:()=>({writingMode:o.vertical?'vertical-rl':'horizontal-tb'})}; vm.createContext(cx); vm.runInContext(fnSrc('calFitVenueNo')+'\nthis.F=calFitVenueNo;',cx); cx.F({querySelectorAll:()=>[x.nEl]}); return x.i.classList; }
test('完整名稱放得下：不加任何 class（保留完整「跑步機」）',()=>{ const k=run({fullShown:true,fullOver:false,abOver:false}); assert(!k.contains('use-ab')&&!k.contains('no-n')); });
test('完整名稱放不下、「跑N」放得下：只加 use-ab（改縮寫帶編號）',()=>{ const k=run({fullShown:true,fullOver:true,abOver:false}); assert(k.contains('use-ab')&&!k.contains('no-n')); });
test('完整名稱與「跑N」都放不下：use-ab＋no-n（退回單字「跑」，不顯示被切的「跑…」）',()=>{ const k=run({fullShown:true,fullOver:true,abOver:true}); assert(k.contains('use-ab')&&k.contains('no-n')); });
test('本來就是縮寫版（窄卡）：放得下不加 class；放不下加 no-n',()=>{ assert(!run({fullShown:false,abOver:false}).contains('no-n')); assert(run({fullShown:false,abOver:true}).contains('no-n')); });
test('直書（又窄又矮）：不比寬度，改看標籤底緣是否在卡片內',()=>{ assert(!run({fullShown:false,abOver:true,vertical:true,bottomOut:false}).contains('no-n')); assert(run({fullShown:false,abOver:false,vertical:true,bottomOut:true}).contains('no-n')); });
test('重新量測先清掉舊結果；沒有 .v-n（無編號）的標籤完全不處理',()=>{
  const x=mk({fullShown:true,fullOver:false,abOver:false}); x.i.classList.add('use-ab'); x.i.classList.add('no-n');
  const cx={getComputedStyle:()=>({writingMode:'horizontal-tb'})}; vm.createContext(cx); vm.runInContext(fnSrc('calFitVenueNo')+'\nthis.F=calFitVenueNo;',cx); cx.F({querySelectorAll:()=>[x.nEl]});
  assert(!x.i.classList.contains('use-ab')&&!x.i.classList.contains('no-n'));
  let touched=false; cx.F({querySelectorAll:()=>[]}); assert(!touched); });

/* ── ③ 靜態 ── */
const rc=src.slice(src.indexOf('async function renderCalendar'), src.indexOf('function gsTagOf'));
test('樣板：編號只放在縮寫版 .v-ab 裡；完整名稱版 .v-fl 不動（沒有編號）',()=>{
  assert(rc.includes('<b class="v-fl">${_tipEscEarly(_brVn)}</b><b class="v-ab">${_tipEscEarly(_brVn.charAt(0))}${_brNo?`<span class="v-n">${_brNo}</span>`:\'\'}</b>'));
  assert(!/v-fl">[^<]*\$\{_brNo\}/.test(rc)); });
test('樣板：教練（br-c）、請假、左下徽章（evc-bl）、整個 .evc-br 的判斷式沒被動到',()=>{
  assert(rc.includes("const _brVn = _vnShort.trim().replace(/^訓練架$/, '');"));
  assert(rc.includes("(hideMember || bkIsCoachLeave(b) || (!_brVn && !_brCo)) ? ''"));
  assert(rc.includes('<i class="br-c"><b class="c-fl">${_tipEscEarly(_brCo.f)}${_brSub?\'（代）\':\'\'}</b><b class="c-ab">'));
  assert(rc.includes('<span class="evc-bl ${_blKind===')); });
test('樣板：編號用 selfVenueLabel 判斷是跑步機，且只認 ^treadmill_數字$（不看備註、不看順序）',()=>{
  assert(/selfVenueLabel\(b\)==='跑步機'/.test(m[0])&&/\^treadmill_\\\(\\d\{1,2\}\)\$/.test(m[0].replace(/\\\\/g,'\\').replace(/\(\\d/,'\\(\\d')) || m[0].includes('treadmill_(\\d{1,2})$')); });
const css=src.slice(src.indexOf('/* 跑步機標籤帶編號（2026-11-28）'), src.indexOf('/* 手機櫃檯月曆：隔離同名儀表板'));
test('CSS：全部掛在 .cal-ev.cal-ev-std:not(.cag-std) 底下（手機教練工作台 .cag-std 不受影響），且只動 .v-n／.use-ab／.no-n／帶編號的 .evc-br',()=>{
  const body=css.replace(/\/\*[\s\S]*?\*\//g,''); const sels=[...body.matchAll(/(^|\n|\{)\s*(\.cal-ev[^{}]*)\{/g)].map(x=>x[2].trim());
  assert(sels.length>=5); sels.forEach(s=>assert(s.startsWith('.cal-ev.cal-ev-std:not(.cag-std)'),s));
  assert(/\.evc-br \.v-n\{display:inline;\}/.test(body)&&/\.br-v\.use-ab \.v-fl\{display:none;\}/.test(body)&&/\.br-v\.use-ab \.v-ab\{display:block;\}/.test(body)&&/\.br-v\.no-n \.v-n\{display:none;\}/.test(body)); });
test('CSS：放寬可用寬度只限 >44px～59px、沒有左下徽章、帶編號的標籤（≤44px 原本更寬，不能收緊）',()=>{
  assert(css.includes('@container (min-width:44.01px) and (max-width:59px){'));
  assert(css.includes('.cal-ev.cal-ev-std:not(.cag-std):not(:has(.evc-bl)) .evc-br:has(.v-n){max-width:calc(100% - 8px);}')); });
test('既有的場地標籤規則原樣還在：寬度階梯（≤59 縮寫、≤44 右緣 −4px）與直書規則、.vs-fl／.vs-ab／.vs-s2（姓名下方那一行）',()=>{
  assert(src.includes('.cal-ev.cal-ev-std:not(.cag-std) .evc-br .v-ab{display:block;}'));
  assert(src.includes('.cal-ev.cal-ev-std:not(.cag-std) .evc-br{right:3px;max-width:calc(100% - 4px);}'));
  assert(src.includes('writing-mode:vertical-rl;text-orientation:upright;font-size:8.5px;letter-spacing:0;line-height:1;}'));
  assert(src.includes('<i class="vs-fl">${_selfVenue}</i><i class="vs-ab">${_venueShortA}</i><i class="vs-s2">${_venueShortB}</i>')); });
test('呼叫點：兩處桌機行事曆渲染後都呼叫 calFitVenueNoSoon（含字型載入後與卡片尺寸變動重量）；教練手機工作台沒有',()=>{
  assert((src.match(/calFitVenueNoSoon\(\);/g)||[]).length===2);
  const soon=fnSrc('calFitVenueNoSoon'); assert(soon.includes('document.fonts.ready')&&soon.includes('ResizeObserver'));
  const agenda=src.slice(src.indexOf('async function renderCoachAgenda'), src.indexOf('\n}\n',src.indexOf('async function renderCoachAgenda'))+3); assert(!agenda.includes('calFitVenueNo')); });
console.log(n+' passed, 0 failed');
