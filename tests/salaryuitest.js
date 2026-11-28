'use strict';
/* 薪資與勞健保四個視窗改版（2026-11-28，統一介面第二批）：只改呈現。
   ① 月度作業「薪資條件」快速設定　② 員工「完整薪資規則」　③ 「全店薪資設定」　④ 個別員工「勞健保」編輯
   這支測試做三件事：
   A. 「計算、讀取、寫入」函式的原始碼雜湊釘住（內容取自改版前的 1ce34ac）——有人動了就會失敗，要改請連同基底一起重算；
   B. 欄位 id／class／事件都還在（程式讀取用的那些）；
   C. 新版面的結構：頂部「正在編輯」橫幅、姓名一律 escH、全店設定分卡、標籤、數字靠右、勞健保改為可捲動內容區。
   畫面量測（375／390／768／桌機、長姓名、長級距…）與送出欄位比對見 docs/handoff/salary-ui-2/。 */
const fs=require('fs'), vm=require('vm'), assert=require('assert/strict'), crypto=require('crypto');
const src=fs.readFileSync(process.env.INDEX_PATH||require('path').join(__dirname,'../index.html'),'utf8');
function fnSrc(name){
  const m=new RegExp('(?:async )?function '+name+'\\(').exec(src); assert(m,'找不到 '+name);
  let d=0,k=src.indexOf('{',m.index); for(;;k++){ if(src[k]==='{')d++; if(src[k]==='}'&&--d===0)break; }
  return src.slice(m.index,k+1);
}
const sha=s=>crypto.createHash('sha256').update(s).digest('hex').slice(0,16);
let n=0; const test=(l,f)=>{ f(); n++; console.log('✓ '+l); };

/* ── A. 沒被動到的函式（雜湊取自基底 1ce34ac）── */
const PINNED={staffHubCondRead:'ac53da434ad845c7',staffHubCondDiff:'540b1c6d6b4fc7b7',staffHubCondPreview:'5d6b874d17104b23',
  staffHubSalaryCondSave:'798ba2bfe6e20757',saveHrSalary:'8932d60c48df9da2',saveSalaryGlobal:'b0674e1b79fa0583',saveInsurance:'b25f7086f459d492',
  insPreview:'6e58181463755284',hrReadTiers:'f439cc81275cebde',hrReadBonus:'28e6f16b3d84e2f7',hrReadTeamTiers:'3fd2e80ca3ff67e4',
  payRulesGapMonths:'2520dd17a53c892d',hrSalaryBodyHtml:'6a968ad3c82b0de0'};
test('計算／讀取／寫入函式原文未改（13 支）：快速設定讀取與差異、各儲存函式、勞健保試算、級距讀取、歷史缺口判斷',()=>{
  Object.keys(PINNED).forEach(k=>assert.equal(sha(fnSrc(k)),PINNED[k],k+' 被改動了')); });

/* ── B. 程式讀取用的 id／class／事件 ── */
const win=(name)=>fnSrc(name);
test('快速設定：欄位 id 與事件都在（shc-base／shc-needduty／shc-dutyrate／shc-ptrate／shc-group／shc-gapok／shc-preview／shc-save）',()=>{
  const f=win('staffHubSalaryCond');
  ['shc-base','shc-needduty','shc-dutyrow','shc-dutyrate','shc-ptrate','shc-group','shc-gapok','shc-preview','shc-save'].forEach(i=>assert(f.includes(i),i));
  assert(f.includes('staffHubCondPreview()')&&f.includes('staffHubSalaryCondSave(')&&f.includes("openHrSalary(${staffHubAttr(id)},'${month}')")); });
test('完整薪資規則：月份／聘僱類型／儲存與各列 class 都在',()=>{
  const f=win('openHrSalary');
  assert(f.includes("openHrSalary('${id}',this.value)")&&f.includes('id="hr-ettype"')&&f.includes("saveHrSalary('${id}')")&&f.includes('hr-sal-body')&&f.includes('hr-tplsrc'));
  const t=win('hrTierRow'),b=win('hrBonusRow'),tt=win('hrTeamTierRow');
  ['ht-min','ht-max','ht-rate','hrTierSumSync'].forEach(x=>assert(t.includes(x),x)); ['hb-th','hb-amt'].forEach(x=>assert(b.includes(x),x)); ['htt-c','htt-a','hr-tt-row'].forEach(x=>assert(tt.includes(x),x));
  assert(win('hrTeamBoxHtml').includes('hr-supbonus')); });
test('全店設定：十個 id、新增級距的 id 規則與計數（_sgInsCount）都在，saveSalaryGlobal 讀的 id 全部有對應欄位',()=>{
  const f=win('openSalaryGlobalEdit')+win('sgInsRowHtml');
  ['sg-renew','sg-bday','sg-sup','sg-div','sg-ldt1','sg-ldb1','sg-ldt2','sg-ldb2','sg-ins','sg-ins-grade-','sg-ins-le-','sg-ins-he-','sg-ins-co-'].forEach(i=>assert(f.includes(i),i));
  assert(f.includes('window._sgInsCount=ins.length')&&win('sgAddInsRow').includes('window._sgInsCount=i+1'));
  const rd=win('saveSalaryGlobal'); const ids=[...rd.matchAll(/'(sg-[a-z0-9]+)'/g)].map(m=>m[1]); assert(ids.length>=8); ids.forEach(i=>assert(f.includes('id="'+i+'"'),i)); });
test('勞健保編輯：八個欄位 id 與 onchange／oninput／儲存事件都在，saveInsurance 讀的 id 全部有對應欄位',()=>{
  const f=win('openInsuranceEdit');
  ['ins-identity','ins-labor','ins-health','ins-pension','ins-grade','ins-enroll','ins-withdraw','ins-unit','ins-preview'].forEach(i=>assert(f.includes('id="'+i+'"'),i));
  assert(f.includes("insPreview('${id}')")&&f.includes("saveInsurance('${id}')")&&f.includes('insPreview(id);'));
  const rd=win('saveInsurance'); [...rd.matchAll(/g\('(ins-[a-z]+)'\)/g)].forEach(m=>assert(f.includes('id="'+m[1]+'"'),m[1])); });

/* ── C. 新版面 ── */
const ui0=src.indexOf('/*UI-SPEC:BEGIN*/'), ui1=src.indexOf('/*UI-SPEC:END*/'); assert(ui0>0&&ui1>ui0);
const css=src.slice(ui0,ui1);
test('新增的 CSS 全在 UI-SPEC 區塊內且都是 ui- 開頭：橫幅 ui-target、標題換行 ui-wraptitle、視窗內容 ui-salbody',()=>{
  const blk=css.slice(css.indexOf('薪資與勞健保視窗（2026-11-28）'));
  [...blk.matchAll(/(^|\n)(\.[a-z0-9_-]+)/g)].forEach(m=>assert(m[2].startsWith('.ui-'),m[2]));
  ['.ui-target{','.ui-target__k{','.ui-target__v{','.ui-target--shop{','.ui-wraptitle{','.ui-salbody{','.ui-salbody input[type=number]{text-align:right'].forEach(x=>assert(blk.includes(x),x)); });
test('沒有改到既有規則：.ui-modal-body／.ui-card／.ui-input 等原樣還在',()=>{
  assert(css.includes('.ui-modal-body{display:flex;flex-direction:column;gap:var(--ui-sp-3);min-width:0;max-height:min(60vh,560px);overflow-y:auto;overflow-x:hidden;padding:2px}'));
  assert(css.includes('.ui-card{background:var(--ui-surface);border:1px solid var(--ui-line)')&&css.includes('.ui-field{display:flex;flex-direction:column;gap:6px;margin-bottom:var(--ui-sp-3);min-width:0}')); });
test('四個視窗頂部都有「正在編輯」橫幅；姓名一律 escH（不再把 c.name 直接塞進樣板）',()=>{
  const q=win('staffHubSalaryCond'),h=win('openHrSalary'),g=win('openSalaryGlobalEdit'),i=win('openInsuranceEdit');
  [q,h,g,i].forEach(f=>assert(f.includes('ui-target__k">正在編輯')));
  assert(q.includes('ui-target__v">${escH(c0.name||\'\')}')&&h.includes('ui-target__v">${escH(c.name||\'\')}')&&i.includes('ui-target__v">${escH(c.name||\'\')}'));
  assert(g.includes('ui-target ui-target--shop')&&g.includes('全店薪資設定')&&g.includes('不是只改某一位'));
  [q,h,i].forEach(f=>assert(!/\$\{c0?\.name\|\|''\}/.test(f.replace(/escH\(c0?\.name\|\|''\)/g,'')),'仍有未跳脫的姓名')); });
test('三個員工視窗標題只寫動作、姓名由橫幅承擔；全店設定標題文字維持「全域薪資制度」；標題都有換行 class',()=>{
  assert(win('staffHubSalaryCond').includes('ui-modal-title ui-wraptitle">薪資條件</div>'));
  assert(win('openHrSalary').includes('ui-modal-title ui-wraptitle">薪資規則</div>'));
  assert(win('openInsuranceEdit').includes('ui-modal-title ui-wraptitle">勞健保</div>'));
  assert(win('openSalaryGlobalEdit').includes('ui-modal-title ui-wraptitle">全域薪資制度</div>')); });
test('保留原有的生效月份、歷史保護與確認勾選：快速設定的「缺歷史依據」警告＋勾選、「只調整本月起」、完整設定的月份章與歷史已鎖定',()=>{
  const q=win('staffHubSalaryCond'),h=win('openHrSalary');
  assert(q.includes('缺歷史依據')&&q.includes('id="shc-gapok"')&&q.includes('只調整本月起')&&q.includes('生效月份：${month.replace(\'-\',\'/\')} 起（過去月份不受影響）'));
  assert(h.includes('歷史月份<b>僅供查閱</b>')&&h.includes("歷史已鎖定")&&h.includes('${_past?\'disabled\':\'\'}')&&h.includes('ui-badge--danger')); });
test('可捲動內容區：四個視窗都用 ui-modal-body ui-salbody，底部取消／儲存在 ui-modal-foot（勞健保原本整個視窗一起捲）',()=>{
  ['staffHubSalaryCond','openHrSalary','openSalaryGlobalEdit','openInsuranceEdit'].forEach(k=>{ const f=win(k); assert(f.includes('class="ui-modal-body ui-salbody"'),k); assert(f.includes('ui-modal-foot'),k); });
  assert(!win('openSalaryGlobalEdit').includes('max-height:62vh')); });
test('全店設定分四張卡、每個欄位都有 label for；勞健保編輯分四張卡、欄位都有 label for',()=>{
  const g=win('openSalaryGlobalEdit')+win('sgInsRowHtml');
  ['獎金與津貼','請假扣薪的時薪分母','主管獎金預設值','勞健保級距表'].forEach(t=>assert(g.includes('ui-card__title">'+t),t));
  [...g.matchAll(/<input[^>]*id="(sg-[a-z0-9${}-]+)"/g)].forEach(m=>assert(g.includes('for="'+m[1]+'"'),'沒有 label：'+m[1]));
  const i=win('openInsuranceEdit'); ['投保資料','保險狀態','即時試算（每月金額）','退保與投保單位'].forEach(t=>assert(i.includes('ui-card__title">'+t),t));
  [...i.matchAll(/<(?:input|select)[^>]*id="(ins-[a-z]+)"/g)].forEach(m=>assert(i.includes('for="'+m[1]+'"'),'沒有 label：'+m[1])); });
test('級距／獎金／團隊門檻列的輸入框都補了 aria-label（原本只有 placeholder）；主管津貼欄也有',()=>{
  const t=win('hrTierRow'),b=win('hrBonusRow'),tt=win('hrTeamTierRow'),tb=win('hrTeamBoxHtml');
  [t,b,tt].forEach(f=>[...f.matchAll(/<input[^>]*class="ui-input[^>]*>/g)].forEach(m=>assert(m[0].includes('aria-label='),m[0].slice(0,60))));
  assert(/id="hr-supbonus" aria-label=/.test(tb)); });
test('新增級距列：渲染同一份樣板，id 為 sg-ins-*-{序號}，級距文字跳脫（含引號／尖括號不破壞屬性）',()=>{
  const ctx={escH:s=>String(s==null?'':s).replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/"/g,'&quot;')};
  vm.createContext(ctx); vm.runInContext(fnSrc('sgInsRowHtml')+'\nthis.R=sgInsRowHtml',ctx);
  const h=ctx.R(3,{grade:'<b>"x"&',le:1145.25,he:0,co:123456789012});
  assert(h.includes('id="sg-ins-grade-3"')&&h.includes('id="sg-ins-le-3"')&&h.includes('id="sg-ins-he-3"')&&h.includes('id="sg-ins-co-3"'));
  assert(h.includes('value="&lt;b>&quot;x&quot;&amp;"')&&!h.includes('<b>"x"'));
  assert(h.includes('value="1145.25"')&&h.includes('value="0"')&&h.includes('value="123456789012"')); });
console.log(n+' passed, 0 failed');
