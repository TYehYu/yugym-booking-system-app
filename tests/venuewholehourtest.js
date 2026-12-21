/* 2026-12-21 場地要整段空著才能排（魚太太：「預約場地都是60分鐘 沒有只使用30分鐘的情況 不能中途換場地」，
   「不論1V1還是1V2 一堂課都是用一個場地」）。
   舊規則：每 30 分鐘時點有位就放行，找不到整段空的台號時回傳最後一號（multi_3）——
   正式資料近 90 天訓練架 3 撞號 12 次（都是錯開半小時），有人得中途換台。
   這支把 venueLoadAt／venueAvailAt／allocateVenue 原始碼抽出來真的跑，用正式資料的實際排法（11/05）驗。 */
const fs=require('fs');
const src=fs.readFileSync(process.env.HOME+'/Projects/yugym-booking-system-app/index.html','utf8');
let pass=0,fail=0;
const ok=(n,c,x)=>{ if(c){pass++;console.log('  ✓ '+n);} else {fail++;console.log('  ✗ '+n+(x!==undefined?'  → '+JSON.stringify(x):''));} };
const g=(a,b)=>{const i=src.indexOf(a); if(i<0) throw new Error('找不到 '+a); return src.slice(i, src.indexOf(b,i)+b.length);};
const VEN=[{id:'multi',name:'史密斯訓練架',capacity:3},{id:'treadmill',name:'跑步機',capacity:2},{id:'group',name:'團課教室',capacity:1}];
const {bkPocketNow}=require('./_pocketenv.js');
const minToTime=m=>String(Math.floor(m/60)).padStart(2,'0')+':'+String(m%60).padStart(2,'0');
const lib=new Function('getVenues','venueCap','venuePriorityFor','timeToMin','bkIsGroup','bkIsSelf','bkPocketNow','minToTime','roomPrepEnabled','isDeskLike',
  [g('function venueLoadAt(','\n}'), g('function venueAvailAt(','\n}'),
   g('function venuePrepAt(','\n}'), g('function venuePrepWhy(','\n}'),
   g('function allocateVenue(','\n}')].join('\n')
  +'\nreturn {venueLoadAt,venueAvailAt,allocateVenue};')(
    ()=>VEN,
    v=>(VEN.find(x=>x.id===v)||{}).capacity||0,
    c=>({'小班肌力':['group'],'運動按摩':['group'],'自主訓練':['multi','group','treadmill']})[c]||['multi','group'],
    t=>{const p=String(t).split(':');return (+p[0])*60+(+p[1]||0);},
    b=>!!b&&b.category==='小班肌力', b=>!!b&&b.category==='自主訓練',
    bkPocketNow, minToTime, ()=>false, ()=>false);
const B=(unit,st,extra)=>Object.assign({id:unit+'@'+st,venue_unit:unit,start_time:st,duration:60,category:'私人教練'},extra||{});
const M=t=>{const p=t.split(':');return (+p[0])*60+(+p[1]);};

console.log('原始碼');
ok('★★ allocateVenue 不再「找不到整段空的就給最後一號」', !/free\.length\?free\[Math\.min\(inf,free\.length-1\)\]:cap/.test(src));
ok('★★ 整段沒有空台就換下一個場地', /if\(free\.length<=inf\) continue;/.test(g('function allocateVenue(','\n}')));
ok('★ venueAvailAt 同一套（畫面說可選 ⇔ 送出配得到）', /const ok=peak<cap && whole;/.test(g('function venueAvailAt(','\n}')));

console.log('\n正式資料 11/05 的排法：10:30 新排一堂 60 分鐘');
/* 訓練架 1：10:00～12:00 連兩堂；訓練架 2：9:30～10:30、11:00～12:00；訓練架 3：10:00～11:00。
   每個半小時都只有 2 台在用，但沒有一台 10:30～11:30 整段空著。 */
const D1105=[B('multi_1','10:00'),B('multi_1','11:00'),B('multi_2','09:30'),B('multi_2','11:00'),B('multi_3','10:00')];
const a1=lib.allocateVenue('私人教練',D1105,M('10:30'),M('11:30'),null);
ok('★★ 教練課：不再給訓練架 3（會跟 10:00 那堂撞），改排團課教室', a1.unit==='group_1' && a1.overflow===true, a1);
const a2=lib.allocateVenue('自主訓練',D1105,M('10:30'),M('11:30'),null);
ok('★★ 自主訓練：一樣改排團課教室', a2.unit==='group_1', a2);
const D1105g=D1105.concat([B('group_1','10:30',{category:'小班肌力'})]);
const a3=lib.allocateVenue('私人教練',D1105g,M('10:30'),M('11:30'),null);
ok('★★ 教室也有課 → 教練課擋下「已額滿」，不會硬塞進訓練架 3', !!a3.error && a3.hardFull===true, a3);
const a4=lib.allocateVenue('自主訓練',D1105g,M('10:30'),M('11:30'),null);
ok('★ 自主訓練還有跑步機可排', a4.unit==='treadmill_1', a4);
const a5=lib.allocateVenue('私人教練',D1105,M('10:30'),M('11:30'),null,'multi');
ok('★★ 指定訓練架（換場地）：整段沒有空台就不給選', !!a5.error, a5);
const av=lib.venueAvailAt(D1105,M('10:30'),M('11:30'),null).find(v=>v.id==='multi');
ok('★★ 建立預約視窗：訓練架淡化，理由寫「沒有一台能整段空著」', av.ok===false && /整段空著/.test(av.why), av);

console.log('\n一般情況照舊');
const a6=lib.allocateVenue('私人教練',[B('multi_1','10:00'),B('multi_2','10:00')],M('10:00'),M('11:00'),null);
ok('還有一台整段空著 → 給那一台（訓練架 3）', a6.unit==='multi_3' && !a6.overflow, a6);
const a7=lib.allocateVenue('私人教練',[B('multi_1','09:30'),B('multi_1','10:30')],M('10:00'),M('11:00'),null);
ok('前後半小時都有人的那台不給，給最小的整段空台（訓練架 2）', a7.unit==='multi_2', a7);
const a8=lib.allocateVenue('私人教練',[B('multi_2','09:00'),B('multi_2','11:00')],M('10:00'),M('11:00'),null);
ok('前一堂剛結束、下一堂剛開始不算撞（訓練架 1 整段空）', a8.unit==='multi_1', a8);
const a9=lib.allocateVenue('私人教練',[B('multi_1','10:00'),B('multi_2','10:00'),B('multi_3','10:00')],M('10:00'),M('11:00'),null);
ok('三台都被占 → 照舊溢出到團課教室', a9.unit==='group_1', a9);
const a10=lib.allocateVenue('私人教練',[B('multi_1','10:00',{no_show:true}),B('multi_2','10:00'),B('multi_3','10:00')],M('10:00'),M('11:00'),null);
ok('標了未到課的那台釋出（跟 08-24 規則一致）', a10.unit==='multi_1', a10);
const a11=lib.allocateVenue('私人教練',[{id:'old',start_time:'10:00',duration:60,category:'私人教練'},B('multi_1','10:30')],M('10:00'),M('11:00'),null);
ok('沒標台號的舊資料先占前面的號碼：給訓練架 3', a11.unit==='multi_3', a11);

console.log('\n畫面和送出同一套');
const cases=[D1105,D1105g,[B('multi_1','10:00'),B('multi_2','09:30'),B('multi_3','10:30')],[B('multi_1','09:30'),B('multi_2','10:30'),B('multi_3','10:00')],[]];
let same=true, bad=[];
cases.forEach((day,k)=>['10:00','10:30'].forEach(t=>{
  lib.venueAvailAt(day,M(t),M(t)+60,null).forEach(v=>{
    const r=lib.allocateVenue(v.id==='group'?'小班肌力':'自主訓練',day,M(t),M(t)+60,null,v.id);
    if(!!r.unit!==v.ok){ same=false; bad.push([k,t,v.id,v.ok,r]); }
  });
}));
ok('★★ 每個場地：視窗說可選 ⇔ 指定它時配得到', same, bad);

console.log('\n櫃檯新增存實際台號、伺服器端再確認（2026-12-21 第二輪）');
const rpcFn=g('async function createBookingViaRpc(','\n}');
ok('★★ 櫃檯一般教練課走 RPC 時把台號一起送（p_venue_unit），不再只送「一般區」', /p_venue_unit:venueUnit\|\|null/.test(rpcFn) && /createBookingViaRpc\(o, tk, ds, ts, idemKey, bk\.venue_unit\)/.test(src));
const mig=fs.readFileSync(process.env.HOME+'/Projects/yugym-booking-system-app/docs/migrations/20261221_venue_whole_hour.sql','utf8');
ok('★★ 資料庫修正：儲存當下拿這一天的交易鎖、確認同一台整段沒人，撞到丟 VENUE.UNIT_BUSY', /pg_advisory_xact_lock\(hashtextextended\('venue-unit-day:'/.test(mig) && /raise exception 'VENUE\.UNIT_BUSY:%'/.test(mig) && /before insert or update on public\.bookings/.test(mig));
ok('★★ 沒改到時間或台號的寫入不檢查（舊的撞號資料照樣能簽到）', /if not v_moved then\s+-- 沒動時段或場地[^\n]*\n\s+if not \(v_old\.status[^\n]*\n\s+return new;/.test(mig));
ok('★★ fn_create_booking 多收 p_venue_unit，同一筆 insert 寫入', /p_venue_unit text DEFAULT NULL::text\)/.test(mig) && /nullif\(btrim\(p_venue_unit\),''\)\);/.test(mig));
ok('★ 有退回用的 SQL', fs.existsSync(process.env.HOME+'/Projects/yugym-booking-system-app/docs/migrations/20261221_venue_whole_hour_rollback.sql'));
const errFn=new Function(g('function bkErrCode(','\n}')+';return bkErrCode;')();
ok('★★ 各 RPC 回的 VENUE.UNIT_BUSY:台號 統一成既有的「場地剛被約走」提示', errFn('VENUE.UNIT_BUSY:multi_3')==='BOOKING.RESOURCE_BUSY' && errFn('POINT.EMPTY')==='POINT.EMPTY');
ok('★ 直接寫入（dbPut）被擋時講人話：哪一台、沒有儲存', /else if\(\/VENUE\\\.UNIT_BUSY\/\.test\(raw\)\)\{[\s\S]{0,600}這次沒有儲存/.test(g('function dbFriendlyError(','\n}')));

console.log('\n第三輪：新約／改期／拖曳／換場地一定要存有效的實際台號');
ok('★★ 資料庫：新增或動到時段／場地時，台號空的丟 VENUE.UNIT_REQUIRED', /if nullif\(btrim\(coalesce\(new\.venue_unit,''\)\),''\) is null then\s+raise exception 'VENUE\.UNIT_REQUIRED'/.test(mig));
ok('★★ 資料庫：只寫場地類型（multi）、一般區、超過台數的丟 VENUE.UNIT_INVALID', /from public\.venues where id = v_vid and coalesce\(active,true\)/.test(mig) && /v_no::int > v_cap/.test(mig) && /raise exception 'VENUE\.UNIT_INVALID:%'/.test(mig));
ok('★ 套用順序寫清楚：SQL 和前端要一起上（舊前端櫃檯新增不送台號會被擋）', /SQL 和 PR #7 的前端要一起上/.test(mig));
ok('★★ 沒台號／台號不對：各 RPC 的錯誤碼統一成 VENUE.UNIT_REQUIRED', errFn('VENUE.UNIT_REQUIRED')==='VENUE.UNIT_REQUIRED' && errFn('VENUE.UNIT_INVALID:multi')==='VENUE.UNIT_REQUIRED');
const memTables=[...src.matchAll(/'VENUE\.UNIT_REQUIRED':'沒有分到實際台號，這次沒有儲存；請重新開啟後再選一次'/g)].length;
ok('★ 會員新增、改期（兩處）、換場地的提示表都有這一句（共 4 處）', memTables===4, memTables);
ok('★ 櫃檯 RPC 的提示（rpcBookingErrMsg）講人話', /VENUE\\\.UNIT_\(REQUIRED\|INVALID\)\/\.test\(String\(code\|\|''\)\)\) return '沒有分到實際台號/.test(g('function rpcBookingErrMsg(','\n}')));
ok('★ 直接寫入（dbPut）被擋時講人話', /VENUE\\\.UNIT_\(REQUIRED\|INVALID\)\/\.test\(raw\)\)\{[\s\S]{0,300}沒有分到實際台號，沒有儲存/.test(g('function dbFriendlyError(','\n}')));
const mvs=g('async function _memVenueSave(','\n}');
ok('★★ 會員換場地一定送實際台號：不再退回只送場地類型（o.unit||S.pick）', !/o\.unit\|\|S\.pick/.test(mvs) && /if\(!o\.unit\)\{ showToast\(/.test(mvs) && /p_venue_unit:o\.unit,/.test(mvs));
const sbt=g('async function _saveBookingTime(','\n}');
ok('★★ 舊資料沒台號、只改備註／代課：不補號（場地原地不動）', /const _keepVenue = !_timeMoved && !pickedVid;/.test(sbt) && /if\(_keepVenue\)\{ vbk\.venue_unit=b\.venue_unit; delete vbk\._venueOverflow; \}/.test(sbt));
ok('★★ 編輯表單：沒台號的舊課教室下拉先選「場地未記錄」，不會被當成換到第一個場地', /\(b\.venue_unit\?'':'<option value="" selected>場地未記錄<\/option>'\)/.test(src));

console.log('\n第四輪：同一台寫法不一樣也當成同一台（Dot 複驗 aa29f4b）');
ok('★★ 資料庫有台號統一寫法的函式 fn_venue_unit_norm（小寫、去空白、空白／連字號換底線、去前導 0、全形數字）', /create or replace function public\.fn_venue_unit_norm\(p text\)/.test(mig) && /translate\(lower\(/.test(mig) && /'\[\\s_-\]\+', '_'/.test(mig) && /'\^\(\[a-z\]\+\)_\?0\*\(\[0-9\]\+\)\$'/.test(mig));
ok('★★ 儲存時先把台號整理成統一寫法', /new\.venue_unit := public\.fn_venue_unit_norm\(new\.venue_unit\);/.test(mig));
ok('★★ 撞台檢查用整理後的台號比對（舊資料寫法不一致也當成同一台）', /and public\.fn_venue_unit_norm\(b\.venue_unit\) = new\.venue_unit/.test(mig) && !/and b\.venue_unit = new\.venue_unit/.test(mig));
ok('★ 只是寫法不同不算換場地（舊資料改備註照常）', /public\.fn_venue_unit_norm\(v_old\.venue_unit\) is distinct from new\.venue_unit/.test(mig));
const rb=fs.readFileSync(process.env.HOME+'/Projects/yugym-booking-system-app/docs/migrations/20261221_venue_whole_hour_rollback.sql','utf8');
ok('★ 退回檔一併拿掉 fn_venue_unit_norm', /drop function if exists public\.fn_venue_unit_norm\(text\);/.test(rb));

console.log('\n課卡顯示實際台號（桌機版型不動）');
const VN={multi:'史密斯訓練架',treadmill:'跑步機',group:'團課教室'};
const vd=new Function('venueName','venueCap',g('function venueDisplay(','\n}')+';return venueDisplay;')(
  u=>u?VN[String(u).split('_')[0]]||'':'', v=>(VEN.find(x=>x.id===v)||{}).capacity||0);
ok('★★ 訓練架寫到第幾台', vd({venue_unit:'multi_2',category:'私人教練'})==='史密斯訓練架 2', vd({venue_unit:'multi_2'}));
ok('★ 跑步機寫到第幾台、團課教室只有一間不加號碼', vd({venue_unit:'treadmill_1'})==='跑步機 1' && vd({venue_unit:'group_1'})==='團課教室');
ok('★★ 舊資料沒台號：寫「場地未記錄」，不猜', vd({category:'私人教練'})==='場地未記錄' && vd({category:'小班肌力'})==='場地未記錄' && vd({category:'場租'})==='');

console.log(`\n${pass} 通過 / ${fail} 失敗`);
process.exit(fail?1:0);
