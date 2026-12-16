/* D06-R02-B：簡易課卡面板 —— 靜態守門（開卡序號、面板樣式、不改共用 modal） */
const fs=require('fs'), path=require('path');
const s=fs.readFileSync(path.join(__dirname,'..','index.html'),'utf8');
let pass=0, fail=0;
const ok=(n,c)=>{ if(c)pass++; else{fail++; console.log('✗ '+n);} };
const fn=name=>{ const a=s.indexOf('async function '+name+'('); return a<0?'':s.slice(a,s.indexOf('\n}\n',a)); };
ok('收卡跳號', /function collapseBkCard\(\)\{\n  window\._bkpSeq\+\+;/.test(s));
ok('expandBkCard 兩條開卡路徑都帶序號', /seq:_seq, pending:true/.test(fn('expandBkCard')) && /acts\.seq=_seq/.test(fn('expandBkCard')));
const pop=fn('bkCardPop');
ok('掛上畫面前再比對一次', pop.indexOf('_seq!==window._bkpSeq) return;   /* D06-R02-B：等資料')>0 && pop.indexOf('_seq!==window._bkpSeq) return;   /* D06-R02-B：等資料')<pop.indexOf('document.body.appendChild(host)'));
ok('只有員工卡變面板', /_panel=_admSheet \?/.test(pop));
ok('面板不沿用桌機錨點定位', /if\(!_panel && !isMobileLayout\(\) && _elOk\)/.test(pop));
ok('面板透明底不模糊', /\.bkp-panel \.mtp-back\{background:transparent;backdrop-filter:none/.test(s));
ok('桌機寬度同 modal-side', /\.bkp-side \.mtp\{left:auto;width:min\(560px,94vw\)/.test(s));
const sm=s.slice(s.indexOf('function showModal(html){'), s.indexOf('function closeModal()'));
ok('showModal 未改', sm.length>0 && !/bkp/.test(sm));
/* R1 */
ok('桌機底層不攔截點擊', /\.bkp-side \.mtp-back\{pointer-events:none;\}/.test(s));
ok('手機底層仍攔截', !/\.bkp-page \.mtp-back\{pointer-events/.test(s) && !/\.bkp-panel \.mtp-back\{[^}]*pointer-events/.test(s));
ok('舊流程不寫共用狀態', (pop.match(/if\(_seq===window\._bkpSeq\) window\._ash(Acts|Swap)=/g)||[]).length===2);
ok('換頁收卡', /if\(key!==CUR_PAGE\)\{[^\n]*collapseBkCard\(\); ashBackDrop\(null\)/.test(s));
ok('移走後不叫回舊卡', /if\(_back&&_back\.moved\) return;/.test(s));
ok('更換課程寫完，換卡就不重開', /if\(_s0===window\._bkpSeq\) await expandBkCard/.test(s));
/* ashBackDrop 行為 */
const src=s.slice(s.indexOf('function ashBackDrop('), s.indexOf('function ashBackArm('));
const run=(busy,bid)=>{ const window={_ashBack:{id:'b1'},_ashBusy:busy}; new Function('window',src+';ashBackDrop('+JSON.stringify(bid)+')')(window); return window._ashBack; };
ok('沒有在途交易：改看別張就清旗標', run(0,'b2')===null);
ok('交易在途：只記號', run(1,'b2').moved===true);
ok('重開同一張：不作廢', run(1,'b1').moved===false);
/* R2：直接驗行為（不靠字串距離） */
async function behavior(){
  const grab=(h,e)=>{ const a=s.indexOf(h); return s.slice(a, s.indexOf(e,a)+e.length); };
  const window={_bkpSeq:0}, opened=[];
  const gate={}; const dbGet=(t,id)=>new Promise(r=>{ gate[id]=()=>r({id}); });
  const open=new Function('window','dbGet','SESSION','bkIsMasked','isMobileLayout','expandBkCard','openBookingDetail','showToast','collapseBkCard',
    grab('async function openCourseCard(','\n}\n')+';return openCourseCard;')(window,dbGet,null,()=>false,()=>false,(el,id)=>opened.push(id),()=>{},()=>{},()=>{});
  const el={classList:{contains:()=>false}};
  const p1=open('slow',el), p2=open('fast',el); gate.fast(); await p2; gate.slow(); await p1;
  ok('行為：後點先回、先點後回，只開後點那張', opened.join()==='fast');
  const w2={}; const back=[];
  const seat=new Function('window','toggleGroupAttend','showToast',
    grab('function ashBackDrop(','\n}\n')+'function ashBackArm(b){window._ashBack={id:b};}'+grab('async function ashSeatAct(','\n}\n')+';return [ashSeatAct,ashBackDrop];')(w2,async()=>back.push(w2._ashBack&&w2._ashBack.moved),()=>{});
  seat[1]('other'); await seat[0]('b1','attend','m1');
  seat[1]('b1');    await seat[0]('b1','attend','m1');
  ok('行為：簽到送出前已改看別張 → 完成後不叫回舊卡', back[0]===true);
  ok('行為：沒換卡 → 照常回原卡', back[1]===false);
  /* D-R1：交易途中主動關卡 → 不叫回；視窗開著時不算主動關卡；提早 return 不留記號 */
  const w3={}, seen=[]; let modal=false, mid=null, collapsed=0;
  const [seat3,close3]=new Function('window','toggleGroupAttend','showToast','collapseBkCard','document',
    grab('function ashBackDrop(','\n}\n')+grab('function bkUserClose(','\n}\n')+'function ashBackArm(b){window._ashBack={id:b};}'+grab('async function ashSeatAct(','\n}\n')+';return [ashSeatAct,bkUserClose];')
    (w3,async()=>{ mid(); seen.push(w3._ashBack&&w3._ashBack.moved); },()=>{},()=>{collapsed++;},{getElementById:()=>modal?{}:null});
  mid=()=>close3(); await seat3('b1','attend','m1');
  ok('行為：交易中主動關卡 → 回呼看到「已離開」', seen[0]===true && collapsed===1);
  ok('行為：沒走到回卡的記號不殘留', w3._ashBack===null);
  w3._bkpWant='b1'; modal=true; await seat3('b1','attend','m1');
  ok('行為：視窗開著時的關卡動作不算離開', seen[1]===false);
  ok('靜態：✕／遮罩／Esc 走 bkUserClose',
    (s.match(/bkUserClose\(\);" aria-label="關閉"/g)||[]).length===2 && s.includes('class="mtp-back" onclick="bkUserClose()"') && s.includes(") bkUserClose();\n  });"));
}
behavior().then(()=>{
console.log(`bkpanel：${pass} 過／${fail} 敗`); process.exit(fail?1:0);
});
