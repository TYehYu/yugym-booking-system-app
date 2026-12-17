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
ok('移走後不叫回舊卡（R3：改看別張即作廢其他操作的返回）', /function ashBackDrop\(bid\)\{ ashReturnInvalidate\(bid\); \}/.test(s) && /function ashReturnInvalidate\(id\)\{[\s\S]*?ashReturnEnd\(c\)/.test(s) && !/_back&&_back\.moved/.test(s));
/* BUG-1217-02：版面防回歸——面板「並排」只能限預約管理（週曆 .cal-body-wrap）且空間夠；其他頁面一律浮動不推擠 */
{ const css=s.slice(0, s.indexOf('</style>'));
  const hits=[]; let i=-1; while((i=css.indexOf('padding-right:var(--bkpw)',i+1))>=0) hits.push(i);
  ok('版面：dock 右內距至少有一條規則', hits.length>=1);
  ok('版面：每條 dock 右內距都限定在含 .cal-body-wrap 的頁面（首頁等不擠壓）', hits.every(h=>{ const sel=css.slice(css.lastIndexOf('}',h)+1, css.lastIndexOf('{',h)); return /body\.bkp-dock/.test(sel) && sel.includes(':has(.cal-body-wrap)'); }));
  ok('版面：dock 右內距只出現在 min-width≥1300px 的媒體查詢內（空間不足改浮動）', hits.every(h=>{ const m=[...css.slice(0,h).matchAll(/@media\s*\(min-width:\s*(\d+)px\)/g)].pop(); return m && +m[1]>=1300; }));
  ok('版面：1300px 起並排時內容仍 ≥880px（0.68×1300，且面板寬 clamp(408,32vw,560)）', 1300-Math.max(408,Math.min(560,0.32*1300))>=880 && /--bkpw:clamp\(408px,32vw,560px\)/.test(css));
  ok('版面：不得對 #app-screen 無條件加 dock 右內距', !/body\.bkp-dock #app-screen\{[^}]*padding-right/.test(css));
  ok('版面：浮動模式仍有面板寬度（bkp-side .mtp 寬度＝--bkpw）', /body\.bkp-dock #bk-card-pop\.admh-pop\.bkp-side \.mtp\{width:var\(--bkpw\);\}/.test(css));
  ok('版面：手機全頁面板規則未被 dock 影響', /#bk-card-pop\.admh-pop\.bkp-page \.mtp\{left:0;width:100%;max-width:none;/.test(css) && !/bkp-dock[^{]*bkp-page/.test(css)); }
ok('更換課程寫完，換卡就不重開', /if\(_s0===window\._bkpSeq\) await expandBkCard/.test(s));
/* R3：舊 _ashBack／moved／ashBackArm 已由逐操作 ashReturn* 取代，以下改驗新機制的行為（用 index.html 內的真函式） */
const RET=s.slice(s.indexOf('const _ashReturns=new Map()'), s.indexOf('function ashReturnModal('));
const DROP=s.slice(s.indexOf('function ashBackDrop('), s.indexOf('/* D06-R02-D-R3：前端操作專屬返回'));
ok('抽出的新機制程式存在', RET.includes('function ashReturnOwns(')&&RET.includes('function ashReturnInvalidate(')&&DROP.includes('function bkUserClose('));
const mk=(env)=>{ env=env||{}; const w={}; const st={modal:false,collapsed:0,seat:null};
  const M={dataset:{}}; const doc={getElementById:id=>id==='modal-bg'&&st.modal?M:null};
  const f=new Function('window','document','SESSION','CUR_PAGE','toggleGroupAttend','groupToggleLeave','groupCancelSeat','collapseBkCard','ashReturnUI',
    RET+DROP+grab2('async function ashSeatAct(')+';return {ashReturnBegin,ashReturnOwns,ashReturnInvalidate,ashReturnEnd,ashBackDrop,bkUserClose,ashSeatAct,rets:_ashReturns};');
  const sess={id:'u1',role:'front_desk',is_manager:false};
  const api=f(w,doc,sess,'g_dashboard',env.attend||(async()=>{}),async()=>{},async()=>{},()=>{st.collapsed++;},()=>({showToast:()=>{}}));
  return {api,st,sess}; };
function grab2(h){ const a=s.indexOf(h); return s.slice(a, s.indexOf('\n}\n',a)+3); }
{ const {api}=mk(); const a=api.ashReturnBegin('b1');
  ok('沒有其他動作：返回仍有效', api.ashReturnOwns(a)===true);
  api.ashBackDrop('b1'); ok('重開同一張：不作廢', api.ashReturnOwns(a)===true);
  api.ashBackDrop('b2'); ok('改看別張：舊操作的返回作廢', api.ashReturnOwns(a)===false && api.rets.size===0); }
{ const {api}=mk(); const a=api.ashReturnBegin('b1'); api.ashBackDrop(null);
  ok('主動關卡（null）：全部返回作廢', api.ashReturnOwns(a)===false); }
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
  /* 簽到途中改看別張 → 完成後不叫回舊卡；沒換卡 → 照常回原卡（交易本身照跑） */
  { let ran=0, owns=[]; let ctx;
    ctx=mk({attend:async(b,sk,ui)=>{ ran++; ctx.api.ashBackDrop('other'); owns.push(ctx.api.ashReturnOwns(ui)); }});
    await ctx.api.ashSeatAct('b1','attend','m1');
    ok('行為：簽到送出前已改看別張 → 交易照跑、完成後不叫回舊卡', ran===1 && owns[0]===false);
    let ran2=0, owns2=[]; const c2=mk({attend:async(b,sk,ui)=>{ ran2++; c2.api.ashBackDrop('b1'); owns2.push(c2.api.ashReturnOwns(ui)); }});
    await c2.api.ashSeatAct('b1','attend','m1');
    ok('行為：沒換卡（重開同一張）→ 照常回原卡', ran2===1 && owns2[0]===true); }
  /* D-R1：交易途中主動關卡 → 不叫回；視窗開著時不算主動關卡；結束後不留記號 */
  { let ctx, owns=[]; ctx=mk({attend:async(b,sk,ui)=>{ ctx.api.bkUserClose(); owns.push(ctx.api.ashReturnOwns(ui)); }});
    await ctx.api.ashSeatAct('b1','attend','m1');
    ok('行為：交易中主動關卡 → 回呼看到「已離開」且已收卡', owns[0]===false && ctx.st.collapsed===1);
    ok('行為：交易結束後不殘留返回記號', ctx.api.rets.size===0);
    let ctx3, owns3=[]; ctx3=mk({attend:async(b,sk,ui)=>{ ctx3.api.bkUserClose(); owns3.push(ctx3.api.ashReturnOwns(ui)); }});
    ctx3.st.modal=true; await ctx3.api.ashSeatAct('b1','attend','m1');
    ok('行為：視窗開著時的關卡動作不算離開', owns3[0]===true);
    { const c=mk(); const a=c.api.ashReturnBegin('b1'); const before=c.api.ashReturnOwns(a); c.sess.id='u2';
      ok('行為：換身分後，舊身分操作的返回作廢（晚到結果不重開）', before===true && c.api.ashReturnOwns(a)===false); } }
  ok('靜態：✕／遮罩／Esc 走 bkUserClose',
    (s.match(/bkUserClose\(\);" aria-label="關閉"/g)||[]).length===2 && s.includes('class="mtp-back" onclick="bkUserClose()"') && s.includes(") bkUserClose();\n  });"));
}
behavior().then(()=>{
console.log(`bkpanel：${pass} 過／${fail} 敗`); process.exit(fail?1:0);
});
