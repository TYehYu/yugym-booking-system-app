// BUG-1216-04-S1：更換票券暫停使用 —— 四個入口一律只顯示提示、零讀寫
const fs=require('fs'),path=require('path'),vm=require('vm');
const src=fs.readFileSync(path.join(__dirname,'..','index.html'),'utf8');
let pass=0,fail=0; const ok=(n,c)=>{c?pass++:fail++;console.log((c?'PASS ':'FAIL ')+n);};
const cut=re=>{const m=src.match(re); if(!m) throw new Error('找不到 '+re); return m[0];};
const code=[cut(/const BK_TKCHG_OFF_MSG=[^\n]*\nfunction bkTkChgOff[^\n]*/),
  ...['function ashSwapToggle\\(','function ashSwapGo\\(','async function openBkTicketChange\\(','async function _doBkTicketChange\\(']
    .map(h=>cut(new RegExp(h+'[\\s\\S]*?\\n\\}')))].join('\n');
(async()=>{
  const calls=[],msgs=[]; const hit=n=>()=>{calls.push(n);};
  const ctx={window:{_ashSwap:{bid:'B',tk:{},open:''}},showToast:m=>msgs.push(m),
    document:{getElementById:hit('dom'),querySelectorAll:hit('dom')},console};
  for(const n of ['dbGet','dbGetAll','dbPut','dbDel','showModal','closeModal','collapseBkCard','doBkTicketChange','listUsableTickets','openBookingDetail']) ctx[n]=hit(n);
  vm.createContext(ctx); vm.runInContext(code,ctx);
  for(const [n,c] of [['課卡其他方案',"ashSwapToggle('M')"],['課卡選票',"ashSwapGo('T')"],['明細／對帳視窗按鈕',"openBkTicketChange('B','close')"],['直接呼叫執行',"_doBkTicketChange('B','T')"]]){
    calls.length=0; msgs.length=0; await vm.runInContext(c,ctx);
    ok(n+'：只提示、零讀寫',calls.length===0&&msgs.join()==='更換票券功能暫停使用，如有需求請聯繫管理人員。');
  }
  ok('畫面不再引導使用者按更換票券',!/按「更換票券」把/.test(src));
  console.log(pass+' PASS, '+fail+' FAIL'); process.exit(fail?1:0);
})();
