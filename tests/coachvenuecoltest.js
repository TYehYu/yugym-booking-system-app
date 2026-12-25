/* 2026-12-21 教練手機行事曆（m-v2）——照魚太太通過的「優化後」教練示範（日期列、場地分欄、時間軸、課卡、一日／七日），
   資料和權限照正式版。魚太太 12/21：「這些更新要建立在之前已經通過審核的介面上」。
   Dot 12/21 審 PR #5／複驗 PR #6 的要求：
   ① 沒有 venue_unit 的舊預約顯示「場地未記錄」，不自動塞進某台訓練架；
   ② 店長仍是教練＋店長權限，不先抓營收再藏；
   ⑥ 首版只給手機（iPad、觸控 Windows 窄視窗、桌機都留舊版），不能只靠畫面寬度判斷；
   同一堂占兩個訓練架，第二架不能看起來是空的。
   這支抽出 index.html 真正的原始碼：開關判斷用假裝置跑、新版畫面用假預約實際算一次 HTML。
   實際版面另用 Chromium 在 375／390／430、橫拿 844×390、iPad、桌機窄視窗、Windows 125%／150% 點驗過（見 PR 說明）。 */
const fs=require('fs'), vm=require('vm');
const src=fs.readFileSync(process.env.HOME+'/Projects/yugym-booking-system-app/index.html','utf8');
let pass=0,fail=0;
const ok=(n,c,x)=>{ if(c){pass++;console.log('  ✓ '+n);} else {fail++;console.log('  ✗ '+n+(x!==undefined?'  → '+JSON.stringify(x).slice(0,300):''));} };
const grabFn=n=>{const m=new RegExp('(?:async )?function '+n+'\\(').exec(src);if(!m)return'';const i=m.index;let d=0;for(let k=src.indexOf('{',i);k<src.length;k++){if(src[k]==='{')d++;else if(src[k]==='}'){d--;if(!d)return src.slice(i,k+1);}}return'';};

console.log('開關：只在觸控手機');
const mv=grabFn('mobileV2On');
ok('★★ 總開關 MOBILE_V2 存在', /const MOBILE_V2=true;/.test(src));
ok('★★ mobileV2On＝isMobileLayout()＋主要輸入是觸控＋螢幕短邊 ≤ 520',
   /isMobileLayout\(\)/.test(mv) && /\(hover: none\) and \(pointer: coarse\)/.test(mv) && /if\(!MOBILE_V2\) return false;/.test(mv) && /shortSide>0 && shortSide<=520/.test(mv));
{
  let CTX={}; const isMobileLayout=()=>CTX.mobile;
  const window={matchMedia:q=>({matches:CTX.coarse&&q==='(hover: none) and (pointer: coarse)'}), get screen(){return {width:CTX.sw,height:CTX.sh};}};
  const mk=flag=>new Function('isMobileLayout','window','MOBILE_V2','return ('+mv+')')(isMobileLayout,window,flag);
  const f=mk(true), run=(mobile,coarse,sw,sh)=>{CTX={mobile,coarse,sw,sh};return f();};
  ok('　　手機直拿 390×844 → 開', run(true,true,390,844)===true);
  ok('　　手機橫拿 844×390 → 開', run(true,true,844,390)===true);
  ok('　　iPad 直拿 820×1180 → 關', run(true,true,820,1180)===false);
  ok('　　iPad mini 直拿 744×1133 → 關', run(true,true,744,1133)===false);
  ok('　　觸控 Windows 拉窄視窗（螢幕 1920×1080）→ 關', run(true,true,1920,1080)===false);
  ok('　　桌機拉窄視窗（滑鼠）→ 關', run(true,false,1920,1080)===false);
  ok('　　桌機一般寬度 → 關', run(false,false,1920,1080)===false);
  const f2=mk(false); CTX={mobile:true,coarse:true,sw:390,sh:844};
  ok('　　總開關關掉 → 手機也回舊版', f2()===false);
}
ok('★ #app-screen.m-v2 跟 desktop-wide／coach-wide 同處切換（登入兩處＋轉向一處）', (src.match(/app\.classList\.toggle\('m-v2', mobileV2On\(\)\);/g)||[]).length===3);

console.log('\n入口：只換教練手機那一頁');
const cv=grabFn('coachCalV2');
ok('★★ 手機切到「依場地」才畫新版，不建舊的日期表頭（不多一次查詢）', /if\(mv2GridOn\(\)\)\{[\s\S]{0,200}window\._admCalHdr='';[\s\S]{0,200}await renderCoachAgenda\(\);[\s\S]{0,80}return;/.test(cv));
const ag=grabFn('renderCoachAgenda');
ok('★★ 只有教練帳號（含店長）且手機切到「依場地」才走新版', /const _mv2=!!\(SESSION && SESSION\.role==='coach'\) && mv2GridOn\(\);/.test(ag));
/* 2026-12-26 網格獨立候選：原「我的／其他」保留到網格獨立驗收（Dot 23:43），預設仍是原畫面 */
ok('★★ 預設仍是「我的／其他」：mv2GridOn＝mobileV2On 且選了 venue', /function mv2GridOn\(\)\{ return mobileV2On\(\) && window\._mv2View==='venue'; \}/.test(src));
ok('★ 原畫面表頭前面加切換列（非手機回空字串）', /const _hdr=mv2ViewSwitchHTML\(\)\+await admCalHeaderHTML\(\);/.test(src) && /if\(!mobileV2On\(\)\) return '';/.test(grabFn('mv2ViewSwitchHTML')));
ok('★ 新版讀的是同一週一到週日（日期列 7 天的堂數），用的還是原本那支 dbBookingsRange', /if\(_mv2\)\{[\s\S]{0,300}heroWeekMonday/.test(ag) && /dbBookingsRange\(/.test(ag));
ok('★ 新版沿用正式版的資料（allBk 已合併同行卡、自己的課判斷、＋預約時段）', /host\.innerHTML=mv2CoachCalHTML\(\{allBk,bookings,isMineBk,isGroupBk,memMap,coachObj,selDate,todayStr,AG_START,AG_END,HOUR_H,yOf,nowMin,addLayer\}\)/.test(ag));
ok('★ 原本兩欄（mine : rest）還在，非新版照舊', /cag-col-mine" data-date="\$\{ds\}"/.test(ag) && /onclick="cagColClick/.test(ag));
ok('★ 新版只加 .m-v2 .mv2cal 範圍的樣式，不動舊版', (()=>{const lines=src.split('\n').filter(l=>/\.mv2-/.test(l)&&/^\s*\./.test(l));return lines.length>20&&lines.every(l=>l.split(',').every(s=>/\.m-v2 \.mv2cal/.test(s)||/\.m-v2 (\.admh-sticky )?\.mv2-(view|cnote)/.test(s)||!/\.mv2-/.test(s)));})());
ok('★ 新版樣式最小字 11px', (()=>{const css=src.split('\n').filter(l=>/^\.m-v2 \.mv2cal/.test(l)).join('\n');const fs=[...css.matchAll(/font-size:(\d+(?:\.\d+)?)px/g)].map(m=>+m[1]);return fs.length&&Math.min(...fs)>=11;})());

console.log('\n新版畫面（用假預約實際算一次）');
const H=grabFn('mv2CoachCalHTML');
const D='2026-12-17';
const bk=(id,d,t,cat,coach,vu,extra)=>Object.assign({id,date:d,start_time:t,duration:60,category:cat,coach_id:coach,status:'booked',venue_unit:vu,member_id:'m'+id},extra||{});
const ALL=[
  bk('b1',D,'10:00','私人教練','c1','multi_1'), bk('b2',D,'10:00','私人教練','c2','multi_2'),
  bk('b4',D,'11:00','小班肌力','c2','group_1',{member_ids:['g1','g2'],member_id:null}),
  bk('b5',D,'11:00','自主訓練',null,'treadmill_1'),
  bk('b8',D,'13:00','私人教練','c2','multi_1'), bk('b8s',D,'13:00','私人教練','c2','multi_3',{sibling_of:'b8'}),
  bk('b9',D,'15:00','私人教練','c1','multi_2'), bk('b9s',D,'15:00','私人教練','c1','multi_3',{sibling_of:'b9'}),
  bk('b6',D,'16:00','私人教練','c3',null), bk('b10',D,'16:00','私人教練','c1',null), bk('b11',D,'10:30','私人教練','c1','multi_1'),
  bk('w1','2026-12-15','10:00','私人教練','c1','multi_1'), bk('w2','2026-12-15','10:30','私人教練','c1','multi_2'),
];
const BK=ALL.filter(b=>!b.sibling_of); // 正式版 mergeSiblingUnits 之後 allBk 不含同行卡；bookings 是原始資料
const ctx={console,Date,Math,JSON,String,Number,Array,Object,Set,Map,
  TODAY:new Date(2026,11,17,9,0,0), window:{_cagSelDate:D},
  esc:s=>String(s==null?'':s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c])),
  escH:s=>ctx.esc(s), ymd:d=>`${d.getFullYear()}-${String(d.getMonth()+1).padStart(2,'0')}-${String(d.getDate()).padStart(2,'0')}`,
  parseYmd:s=>{const [y,m,dd]=String(s).split('-').map(Number);return new Date(y,m-1,dd);},
  timeToMin:t=>{const [h,m]=String(t).split(':').map(Number);return h*60+(m||0);},
  heroWeekMonday:ds=>{const d=ctx.parseYmd(ds);const w=(d.getDay()+6)%7;d.setDate(d.getDate()-w);return d;},
  bkCC:b=>b.category==='小班肌力'?'group':'pt', bkName:(b,nm)=>nm(b.member_id)||'', bkStampKind:b=>b.status==='checked_in'?'done':null,
  bkIsCoachLeave:()=>false, bkCoachId:b=>b.coach_id||null, coachTagColor:()=>({bg:'#eee',fg:'#333'}), coachDisp:c=>c&&c.name,
  allocateVenue:()=>({toVid:'multi'}), nowMinOfDay:()=>540,
  bkPocketNow:b=>(b&&b.category==='小班肌力')?{prepMin:15}:{}, GRP_PREP_FROM:'2026-10-01', mv2ViewSwitchHTML:()=>'<div class="mv2-view"></div>',
  minToTime:m=>String(Math.floor(m/60)).padStart(2,'0')+':'+String(m%60).padStart(2,'0'),
};
const names={c1:'SANDY',c2:'MANGO',c3:'BARRY'};
const COACHES=Object.fromEntries(Object.entries(names).map(([id,name])=>[id,{id,name}]));
let html='', err=null;
try{
  vm.createContext(ctx); vm.runInContext(grabFn('cagFabHTML')+';'+H+';this.__H=mv2CoachCalHTML;',ctx);
  const o={allBk:BK,bookings:ALL,isMineBk:b=>b.coach_id==='c1',isGroupBk:b=>b.category==='小班肌力',memMap:{mb1:'陳小安（VIP）',mb2:'林大明'},
    coachObj:COACHES,selDate:D,todayStr:D,AG_START:9,AG_END:22,HOUR_H:64,yOf:t=>(ctx.timeToMin(t)-540)/60*64,nowMin:540,addLayer:'<div class="cag-addlayer"></div>'};
  vm.runInContext('_mv2CalMode="day"',ctx);
  html=ctx.__H(o);
}catch(e){err=e.message;}
if(err && /is not defined/.test(err)){ // 第一次：把 _mv2CalMode 也放進來
  try{ vm.runInContext('var _mv2CalMode="day";'+H+';this.__H=mv2CoachCalHTML;',ctx); err=null;
    html=ctx.__H({allBk:BK,bookings:ALL,isMineBk:b=>b.coach_id==='c1',isGroupBk:b=>b.category==='小班肌力',memMap:{mb1:'陳小安（VIP）',mb2:'林大明'},
      coachObj:COACHES,selDate:D,todayStr:D,AG_START:9,AG_END:22,HOUR_H:64,yOf:t=>(ctx.timeToMin(t)-540)/60*64,nowMin:540,addLayer:'<div class="cag-addlayer"></div>'});
  }catch(e){err=e.message;}
}
ok('　　算得出畫面、沒有錯誤', !err && /class="cag-wrap mv2cal"/.test(html), err);
const card=id=>(html.match(new RegExp('<(button|div) [^>]*class="mv2-card[^"]*"[^>]*data-(?:bid|lid)="'+id+'"[^>]*>[\\s\\S]*?</\\1>'))||[''])[0];
ok('★★ 示範的一日／七日切換、週標題 ‹ ›', /class="mv2-seg"/.test(html) && /id="mv2Prev"/.test(html) && /id="mv2Next"/.test(html));
ok('★★ 示範的日期列：7 天、今天和選中的那天、堂數（不算跑步機）', (html.match(/class="mv2-wd[ "]/g)||[]).length===7 && /class="mv2-wd on today"[^>]*data-d="2026-12-17"/.test(html.replace(/data-d="([^"]+)"([^>]*)class="mv2-wd on today"/,'class="mv2-wd on today" data-d="$1"')) , (html.match(/<button[^>]*mv2-wd[^>]*>/g)||[]).slice(0,7));
ok('★★ 表頭：訓練架 1／2／3、教室，有沒場地的預約時多一欄「場地未記錄」', /id="mv2VenueHead"/.test(html) && /訓練架[\s\S]{0,40}1/.test(html) && /教室/.test(html) && /場地[\s\S]{0,30}未記錄/.test(html));
ok('★★ 教練端不放跑步機', !card('b5'));
ok('★★ 沒有 venue_unit → 放在「場地未記錄」那欄', /data-unit="4"/.test(card('b6')), card('b6').slice(0,160));
ok('★ 照 venue_unit 放欄：訓練架 1 → 0、訓練架 2 → 1、教室 → 3', /data-unit="0"/.test(card('b1')) && /data-unit="1"/.test(card('b2')) && /data-unit="3"/.test(card('b4')));
ok('★★ 自己的課：按鈕、點了照正式版 wtlCardClick 開課卡、顯示會員名（去掉括號）', /^<button/.test(card('b1')) && /onclick="wtlCardClick\('b1',this\)"/.test(card('b1')) && /陳小安/.test(card('b1')) && !/VIP/.test(card('b1')));
ok('★★ 別人的課：照正式版不能點，只寫教練名不寫會員名', /^<div/.test(card('b2')) && !/onclick/.test(card('b2')) && /MANGO/.test(card('b2')) && !/林大明/.test(card('b2')));
ok('★★ 一堂課只用一個場地（魚太太 12/21）：每筆預約只畫在自己那一欄，沒有「同堂」佔位、沒有跨兩欄', /data-unit="0"/.test(card('b8')) && /data-unit="1"/.test(card('b9')) && !/mv2-sibocc/.test(html) && !/\d 台/.test(html) && !/data-unit="\d\+/.test(html));
ok('★ 新版不讀同行列（sibling_of）來畫第二台', !/sibling_of/.test(H));
ok('★★ 同一台時間錯開重疊（訓練架 1 的 10:00 和 10:30）：先開始的照樣全寬，晚開始的往右縮一半疊上去，兩張都露著（Dot 12/21 複驗）', /data-lane="0\/2 step"/.test(card("b1")) && /data-lane="1\/2 step"/.test(card("b11")) && /data-unit="0"/.test(card('b11')), [card('b1').slice(0,200),card('b11').slice(0,200)]);
ok('★★ 「場地未記錄」同時兩堂（16:00）：並排，自己的那堂是可以點的按鈕', /data-unit="4"/.test(card('b10')) && /^<button/.test(card('b10')) && (card('b6').match(/data-lane="(\d)\/2 split"/)||[])[1]!==(card('b10').match(/data-lane="(\d)\/2 split"/)||[])[1] && /data-lane="\d\/2 split"/.test(card("b6")));
ok('★★ 日期下面的堂數只算自己的課（魚太太 12/21），不算別人的、團課教練不是自己也不算', /data-d="2026-12-17"[^>]*aria-label="12\/17 自己的課 4 堂"/.test(html) && /aria-label="12\/15 自己的課 2 堂"/.test(html), (html.match(/aria-label="12\/1[57][^"]*"/g)||[]));
ok('★ 「＋預約時段」沿用正式版那層', /class="cag-addlayer"/.test(html));
/* 2026-12-26 網格獨立候選（Dot 23:43 第 3 項）：半小時格線、團課準備塊、場地已滿只是把原規則畫出來 */
let g2='';
try{ vm.runInContext('_mv2CalMode="day"',ctx); g2=ctx.__H({allBk:BK,bookings:ALL,isMineBk:b=>b.coach_id==='c1',isGroupBk:b=>b.category==='小班肌力',memMap:{},coachObj:COACHES,selDate:D,todayStr:D,AG_START:540,AG_END:1320,HOUR_H:64,yOf:m=>(m-540)/60*64,nowMin:540,addLayer:''}); }catch(e){g2='ERR '+e.message;}
ok('★★ 縱軸 30 分鐘一格（9:00–22:00 共 26 格）：整點實線、半點虛線', (g2.match(/class="mv2-hl"/g)||[]).length===13 && (g2.match(/class="mv2-hl half"/g)||[]).length===13, g2.slice(0,120));
/* 這組假資料有「場地未記錄」那一欄，共 5 欄，教室是第 4 欄（左邊 60%） */
ok('★★ 團課準備塊：問 bkPocketNow().prepMin，只畫在那堂團課自己那一欄（教室），10:45–11:00', /class="mv2-prep" data-prep="b4" style="top:\d+px;height:\d+px;left:calc\(60% \+ 2px\)/.test(g2) && (g2.match(/class="mv2-prep"/g)||[]).length===1 && /aria-label="10:45–11:00 團課準備"/.test(g2), (g2.match(/<div class="mv2-prep"[^>]*>/)||[''])[0]);
ok('★ 準備塊規則照 venuePrepAt：未到課不畫、GRP_PREP_FROM 之前不畫', /b\.no_show===true\) return;/.test(H) && /String\(b\.date\)<GRP_PREP_FROM\) return;/.test(H));
ok('★★ 「已滿／教室」標籤用原本的 allocateVenue（排一堂 60 分鐘教練課），不新寫可預約規則', /allocateVenue\('私人教練', vAll, m, m\+60, null\)/.test(H) && !/venueAvailAt|validateBooking/.test(H));
ok('★ 新版表頭有「我的／其他｜依場地」切換', /class="mv2-view"/.test(html));
let wk='';
try{ vm.runInContext('_mv2CalMode="week"',ctx); wk=ctx.__H({allBk:BK,bookings:ALL,isMineBk:b=>b.coach_id==='c1',isGroupBk:()=>false,memMap:{},coachObj:COACHES,selDate:D,todayStr:D,AG_START:9,AG_END:22,HOUR_H:64,yOf:()=>0,nowMin:540,addLayer:''}); }catch(e){wk='ERR '+e.message;}
ok('★★ 七日：只列自己的課，同一小時兩堂寫「2 堂」、點了跳到那天', /id="mv2Week"/.test(wk) && /class="mv2-wb many"[\s\S]{0,200}2 堂/.test(wk) && /mv2CalPick\('2026-12-15'\)/.test(wk) && !/data-bid="b2"/.test(wk) && !/data-bid="b8"/.test(wk), wk.slice(0,200));

console.log(`\n${pass} 通過，${fail} 失敗`);
process.exit(fail?1:0);
