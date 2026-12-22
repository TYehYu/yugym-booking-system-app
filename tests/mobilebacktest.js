/* 2026-12-22 手機驗收 高2：手機返回鍵／返回手勢不再直接離開系統。
   從 index.html 抽出 MOBILE_BACK 那一段實跑（假的 history／document），驗：
   守衛只在手機版面＋已登入時墊；返回先關最上層、再回上一頁、都沒有才離開；
   分頁紀錄回首頁清空、繞回去截斷；桌機不碰歷史。 */
const fs=require('fs'), vm=require('vm');
const src=fs.readFileSync(process.env.HOME+'/Projects/yugym-booking-system-app/index.html','utf8');
let pass=0,fail=0;
const ok=(n,c,x)=>{ if(c){pass++;console.log('  ✓ '+n);} else {fail++;console.log('  ✗ '+n+(x!==undefined?'  → '+JSON.stringify(x):''));} };
const a=src.indexOf('const MOBILE_BACK=true;'), b=src.indexOf('function navTo(key, gkey, returnContext){');
ok('找得到 MOBILE_BACK 區塊（在 navTo 之前）', a>0 && b>a);
const mod=src.slice(a,b);

function sandbox(opts={}){
  const log=[]; const listeners={};
  const layers=new Map();   // selector → {z, closed:fn}
  const mkEl=(sel,z)=>({sel,z,isConnected:true,_closed:false,click(){this.isConnected=false;},remove(){this.isConnected=false;},classList:{remove(){}},
    compareDocumentPosition(o){ return o._order>this._order?4:2; }, dispatchEvent(){ this.isConnected=false; }});
  let order=0;
  const ctx={
    console, Node:{DOCUMENT_POSITION_FOLLOWING:4}, Event:function(t){this.type=t;},
    SESSION:opts.noSession?null:{role:opts.role||'coach'}, window:{_loggingOut:false},
    CUR_PAGE:'coach_today', CUR_GROUP:null,
    MOBILE_ADMIN_NAV:[{key:'g_dashboard'}], MOBILE_FRONTDESK_NAV:[{key:'fd_calendar'}], NAV:{member:[{key:'mem_bookings'}]},
    mobileCoachNavItems:()=>[{key:'coach_today'},{key:'coach_calendar'}],
    isMobileLayout:()=>!opts.desk,
    history:{ state:null, length:2,
      replaceState(s){ this.state=s; log.push('replace'); },
      pushState(s){ this.state=s; this.length++; log.push('push'); },
      back(){ log.push('back'); } },
    getComputedStyle:el=>({display:'block',visibility:'visible',zIndex:String(el.z)}),
    document:{ body:{}, documentElement:{}, querySelectorAll(sel){ const l=layers.get(sel); return l&&l.isConnected?[l]:[]; },
      addEventListener(t,f){ listeners['doc:'+t]=f; } },
    MutationObserver:function(){ this.observe=()=>{}; },
    setTimeout:(f)=>f(),
    navCalls:[],
  };
  ctx.addEventListener=(t,f)=>{ listeners[t]=f; };
  ctx.window.addEventListener=ctx.addEventListener;
  ctx.navTo=(k,g)=>{ ctx.navCalls.push(k); ctx.mbkOnNav(k,g); ctx.CUR_PAGE=k; };
  ctx.closeModal=()=>{ const l=layers.get('#modal-bg'); if(l) l.isConnected=false; log.push('closeModal'); };
  ctx.bkUserClose=()=>{ const l=layers.get('#bk-card-pop'); if(l) l.isConnected=false; log.push('bkUserClose'); };
  ctx.bkFullDetailClose=()=>{ const l=layers.get('#bk-fd'); if(l) l.isConnected=false; log.push('bkFullDetailClose'); };
  vm.createContext(ctx);
  vm.runInContext(mod.replace(/^const /gm,'var '),ctx);
  ctx.open=(sel,z)=>{ const e=mkEl(sel,z); e._order=order++; layers.set(sel,e); };
  ctx.pop=(state)=>listeners['popstate']({state});
  ctx.go=(k)=>{ ctx.mbkOnNav(k); ctx.CUR_PAGE=k; };
  ctx.log=log; ctx.layers=layers;
  return ctx;
}

console.log('① 什麼時候墊守衛');
{ const s=sandbox(); s.mbkSync(); ok('首頁、沒開東西：不墊（返回就離開）', !s._mbk.armed && !s.log.includes('push'));
  s.open('#modal-bg',9750); s.mbkSync(); ok('開了彈窗：墊一筆守衛', s._mbk.armed && s.log.filter(x=>x==='push').length===1);
  s.mbkSync(); ok('已經墊了不重複墊', s.log.filter(x=>x==='push').length===1); }
{ const s=sandbox({desk:true}); s.open('#modal-bg',9750); s.mbkSync(); ok('桌機：不碰瀏覽器歷史', !s._mbk.armed && s.log.length===0); }
{ const s=sandbox({noSession:true}); s.open('#modal-bg',9750); s.mbkSync(); ok('沒登入（登入頁）：不墊', !s._mbk.armed); }

console.log('\n② 返回的順序：最上層 → 上一頁 → 離開');
{ const s=sandbox();
  s.go('coach_calendar'); s.go('coach_plans');
  ok('換了兩頁，記下來處', JSON.stringify(s._mbk.stack.map(x=>x.key))==='["coach_today","coach_calendar"]', s._mbk.stack);
  s.open('#bk-card-pop',9000); s.open('#bk-fd',9500); s.mbkSync();
  s.pop({ygBase:1}); ok('返回①：先關完整明細（z 最高）', s.log.includes('bkFullDetailClose') && !s.log.includes('bkUserClose'));
  ok('　　處理完還有東西 → 再墊守衛', s._mbk.armed);
  s.pop({ygBase:1}); ok('返回②：再關課卡', s.log.includes('bkUserClose') && s.CUR_PAGE==='coach_plans');
  s.pop({ygBase:1}); ok('返回③：回上一頁', s.CUR_PAGE==='coach_calendar');
  s.pop({ygBase:1}); ok('返回④：回首頁', s.CUR_PAGE==='coach_today' && s._mbk.stack.length===0);
  ok('　　首頁沒東西了 → 不再墊守衛', !s._mbk.armed);
  const backs=s.log.filter(x=>x==='back').length; ok('　　前面四次都沒有真的離開', backs===0, s.log); }
{ const s=sandbox(); s.open('#modal-bg',9750); s.mbkSync(); s.layers.get('#modal-bg').isConnected=false;   // 使用者按 ✕ 關掉
  s.pop({ygBase:1}); ok('守衛還在但東西已經關了：這次返回就離開', s.log.includes('back')); }
{ const s=sandbox(); s.open('#modal-bg',9750); s.mbkSync(); s.pop({ygBack:1}); ok('按「下一頁」回到守衛：只記成已墊，不做事', s._mbk.armed && !s.log.includes('closeModal')); }
{ const s=sandbox(); s.pop({}); ok('不是我們墊的那筆（沒墊過）：不攔', !s.log.includes('back') && s.navCalls.length===0); }
{ const s=sandbox(); s.open('#modal-bg',9750); s.mbkSync(); s.SESSION=null; s.pop({ygBase:1}); ok('登出後按返回：照一般返回走（不多按一次）', s.log.includes('back') && !s.log.includes('closeModal')); }

console.log('\n③ 分頁紀錄');
{ const s=sandbox(); s.go('coach_calendar'); s.go('coach_today'); ok('點首頁＝清空', s._mbk.stack.length===0); }
{ const s=sandbox(); s.go('coach_calendar'); s.go('coach_plans'); s.go('coach_calendar');
  ok('繞回去過的頁：截斷，不越堆越長', JSON.stringify(s._mbk.stack.map(x=>x.key))==='["coach_today"]', s._mbk.stack); }
{ const s=sandbox(); s.go('coach_today'); ok('重繪同一頁不算換頁', s._mbk.stack.length===0); }
{ const s=sandbox(); for(let i=0;i<30;i++) s.go('p'+i); ok('最多記 20 頁', s._mbk.stack.length===20); }
{ const s=sandbox({role:'admin'}); ok('首頁＝手機底部導覽第一顆（管理員）', s.mbkHome()==='g_dashboard'); }
{ const s=sandbox({role:'front_desk'}); ok('　　櫃檯', s.mbkHome()==='fd_calendar'); }
{ const s=sandbox({role:'member'}); ok('　　會員', s.mbkHome()==='mem_bookings'); }

console.log('\n④ 接線');
ok('navTo 開頭記來處（在 more_menu 之後，帳號選單那種不算換頁）',
  /if\(key==='more_menu'\)\{ openMoreMenu\(\); return; \}\n  try\{ mbkOnNav\(key, gkey\); \}catch\(_\)\{\}/.test(src));
ok('登出清空分頁紀錄', /async function doLogout\(\)\{[^\n]*mbkReset\(\)/.test(src));
ok('關閉一律走各彈窗原本的函式（課卡 bkUserClose、彈窗 closeModal、明細 bkFullDetailClose）',
  /\['#bk-card-pop', \(\)=>bkUserClose\(\)\]/.test(mod) && /\['#modal-bg', \(\)=>\{[^\]]*closeModal\(\); \}\]/.test(mod) && /\['#bk-fd', \(\)=>bkFullDetailClose\(\)\]/.test(mod));
ok('掃碼打卡的彈窗：返回時先關相機', /window\._scanInModal\)\{ try\{ stopScan\(\); \}/.test(mod));
const fnNames=[...mod.matchAll(/\(\)=>([a-zA-Z_]+)\(\)/g)].map(m=>m[1]);
const missing=fnNames.filter(n=>!new RegExp('function '+n+'\\(').test(src));
ok('表裡每個關閉函式都真的存在', missing.length===0, missing);
console.log(`\n${pass} 過 / ${fail} 失敗`); process.exit(fail?1:0);
