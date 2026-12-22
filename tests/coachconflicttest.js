/* 2026-12-22 團課換教練／共用防衝堂（候選）。
   魚太太：「場地有空不代表教練有空，兩種規則必須同時成立」「未到課仍占用原時段 …… 只有取消才依既有規則釋出」
   「團課換主責保留原本『只換本堂/連續後續課』的操作。已成功的堂數保留，衝堂或資料有變動的堂數不改，逐堂顯示結果；
    失聯只查回，不自動重送」「主責與代課必須分開判斷。新主責就是既有代課時，才清除重複代課；其他代課維持既有規則」
   「同時檢查不同場地的教練衝堂、恢復預約及取消代課」。
   這支從 index.html 抽出 coachSlotClash／coachDayRows／grpCoach* ／bkOrbitSubSet／_bkOrbitOwnerSet 真的跑。
   資料庫那一道（trg_bookings_coach_conflict）的 29 項在 docs/coach-conflict/cases_test.sql（測試庫跑、整段回滾）。 */
const fs=require('fs');
const src=fs.readFileSync(process.env.HOME+'/Projects/yugym-booking-system-app/index.html','utf8');
let pass=0,fail=0;
const ok=(n,c,x)=>{ if(c){pass++;console.log('  ✓ '+n);} else {fail++;console.log('  ✗ '+n+(x!==undefined?'  → '+JSON.stringify(x):''));} };
const g=(a,b)=>{const i=src.indexOf(a); if(i<0) throw new Error('找不到 '+a); return src.slice(i, src.indexOf(b,i)+b.length);};
const timeToMin=t=>{const p=String(t).split(':');return (+p[0])*60+(+p[1]||0);};
const D='2027-03-15';
const B=(id,coach,st,extra)=>Object.assign({id,date:D,coach_id:coach,substitute_coach_id:null,start_time:st,duration:60,status:'booked',category:'私人教練',venue_unit:'multi_1'},extra||{});

/* ── 假的 Supabase：記下每一次 update 與條件；select 那條回 dayRows ── */
function mkSb(env){
  return { from(t){
    const st={t, filters:[], payload:null, mode:'select'};
    const b={
      select(){ if(st.mode==='update'){ return { maybeSingle:async()=>{ env.updates.push(st); const r=await env.onUpdate(st); return Object.assign({status:r&&r.error?400:200},r); } }; } return b; },
      update(p){ st.mode='update'; st.payload=p; return b; },
      eq(k,v){ st.filters.push(['eq',k,v]); return b; },
      is(k,v){ st.filters.push(['is',k,v]); return b; },
      then(res,rej){ if(env.dayFail) return Promise.resolve({data:null,error:{message:'Failed to fetch'},status:0}).then(res,rej);
        return Promise.resolve({data:env.dayRows.filter(x=>x.date===(st.filters.find(f=>f[1]==='date')||[])[2]),error:null,status:200}).then(res,rej); }
    };
    return b;
  } };
}
function load(env){
  const code=[g('function coachSlotClash(','\n}'), g('async function coachDayRows(','\n}'),
    g('async function coachCondUpdate(','\n}'), g('function coachWriteMsg(','\n}'),
    g('function grpCoachScopeKey(','\n}'), g('function grpCoachNextSub(','\n}'),
    g('async function grpCoachOne(','\n}'), g('async function grpCoachUnknown(','\n}'),
    g('async function bkOrbitSubSet(','\n}'), g('async function _bkOrbitOwnerSet(','\n}'),
    g('async function grpCoachPick(','\n}'), g('async function grpCoachSet(','\n}'),
    g('function grpCoachRunLater(','\n'), g('async function grpCoachRun(','\n'), g('async function _grpCoachRun(','\n}'),
    g('function scAllBtn(','\n')].join('\n');
  return new Function('sb','tbl','dbGetAll','dbGet','dbPut','dbCacheApply','mchgNotify','timeToMin','showToast','collapseBkCard','navTo','CUR_PAGE','bkCanSub','closeModal','bkHoldExpired',
    'dbFriendlyError','isDeskLike','coachDisp','escH','showModal','grpSeriesLater','scSeriesList','scGrpKind','uiBusy','onceAct','dbCacheClear','cxSafeFocus','window','ashEditAsk',
    code+'\nreturn {coachSlotClash,coachDayRows,coachCondUpdate,grpCoachScopeKey,grpCoachNextSub,grpCoachOne,bkOrbitSubSet,_bkOrbitOwnerSet,grpCoachPick,grpCoachSet,grpCoachRunLater,grpCoachRun};')(
    env.sb, t=>t, async()=>{ if(env.cacheFail) throw new Error('x'); return env.coachesTable||env.dayRows; }, env.dbGet,
    async(s,o)=>{env.puts.push(o);}, ()=>{}, ()=>{}, timeToMin,
    m=>env.toasts.push(m), ()=>{}, ()=>{}, 'x', ()=>true, ()=>{env.closed++;},
    b=>!!(b&&b.pending_contract&&!b.ticket_id&&!b.contract_id&&b.member_id&&b.status!=='cancelled'&&String(b.date||'')<'2026-12-22'),
    (e)=>new Error(String(e&&e.message||e)), ()=>true, c=>c.name, x=>String(x), h=>{env.modals.push(h);},
    async()=>env.series||{series:[],solo:[]}, l=>(l||[]).map(x=>x.date).join(','), ()=>'', ()=>()=>{}, (k,f)=>f(), ()=>{}, ()=>{}, env.win, ()=>{});
}
function mkEnv(rows, opts){
  const env={dayRows:rows.map(r=>Object.assign({},r)), updates:[], puts:[], toasts:[], modals:[], reads:0, closed:0, win:{}};
  env.db=Object.fromEntries(env.dayRows.map(r=>[r.id,Object.assign({},r)]));
  env.dbGet=async(s,id)=>{ env.reads++; if(opts&&opts.readFail&&env.reads>1) throw new Error('offline'); return env.db[id]?Object.assign({},env.db[id]):null; };
  if(opts&&opts.dayFail) env.dayFail=true;
  env.onUpdate=(opts&&opts.onUpdate)||(st=>{ const id=st.filters.find(f=>f[1]==='id')[2]; const row=Object.assign({},env.db[id],st.payload); env.db[id]=row; return {data:row,error:null}; });
  env.sb=mkSb(env);
  env.lib=load(env);
  return env;
}

console.log('原始碼');
const vb=g('async function validateBooking(','\n}');
ok('★ validateBooking 的教練衝堂改呼叫 coachSlotClash', /coachSlotClash\(sameDay, actingCoach, date, ns, ne, bk\.id\)/.test(vb));
ok('★ 代課 bkOrbitSubSet 改呼叫 coachSlotClash＋當天最新課表', /coachDayRows\(b\.date\)/.test(g('async function bkOrbitSubSet(','\n}')) && /coachSlotClash\(rows, acting/.test(g('async function bkOrbitSubSet(','\n}')));
ok('★ 單堂換主責 _bkOrbitOwnerSet 同一支', /coachDayRows\(b\.date\)/.test(g('async function _bkOrbitOwnerSet(','\n}')) && /coachSlotClash\(rows, cid/.test(g('async function _bkOrbitOwnerSet(','\n}')));
ok('★ 單堂代課／換主責不再整筆回寫（只改教練欄位）', !/dbPut\('bookings'/.test(g('async function bkOrbitSubSet(','\n}')) && !/dbPut\('bookings'/.test(g('async function _bkOrbitOwnerSet(','\n}')));
ok('★ 讀不到當天課表回 null（無法確認），不當成空課表、不退回快取', /return null;\n  \}\n  try\{ return \(\(await dbGetAll\('bookings'\)\)\|\|\[\]\)/.test(g('async function coachDayRows(','\n}')));
ok('★ 團課換主責 grpCoachOne 同一支', /coachSlotClash\(rows, newActing, x\.date/.test(g('async function grpCoachOne(','\n}')));
ok('★ 舊的三份各自比對（x.substitute_coach_id||x.coach_id)!==cid）已移除', !/\(x\.substitute_coach_id\|\|x\.coach_id\)!==cid\) return false;/.test(src));
ok('dbFriendlyError 認得資料庫擋下的 BOOKING.TIME_CONFLICT', /else if\(\/BOOKING\\\.TIME_CONFLICT\/\.test\(raw\)\)/.test(src));
ok('團課換主責不碰票券、名單、簽到：只送 coach_id／substitute_coach_id', /coachCondUpdate\(x, \{coach_id:cid, substitute_coach_id:newSub\}\)/.test(g('async function grpCoachOne(','\n}'))
   && /for\(const k of \['coach_id','substitute_coach_id'\]\)/.test(g('async function coachCondUpdate(','\n}')));

(async()=>{
console.log('\ncoachSlotClash 規則');
{
  const {coachSlotClash:C}=mkEnv([]).lib;
  const M=timeToMin;
  ok('★ 不同場地也算撞（訓練架 vs 團課教室）', !!C([B('a','CA','10:00',{venue_unit:'group_1',category:'小班肌力'})],'CA',D,M('10:30'),M('11:30'),'x'));
  ok('相鄰不撞（10:00–11:00 vs 11:00）', !C([B('a','CA','10:00')],'CA',D,M('11:00'),M('12:00'),'x'));
  ok('相鄰不撞（09:00 結束在 10:00）', !C([B('a','CA','10:00')],'CA',D,M('09:00'),M('10:00'),'x'));
  ok('★ 未到課（狀態）照樣占', !!C([B('a','CA','10:00',{status:'no_show'})],'CA',D,M('10:00'),M('11:00'),'x'));
  ok('★ 未到課（旗標）照樣占', !!C([B('a','CA','10:00',{no_show:true})],'CA',D,M('10:00'),M('11:00'),'x'));
  ok('★ 取消才釋出', !C([B('a','CA','10:00',{status:'cancelled'})],'CA',D,M('10:00'),M('11:00'),'x'));
  ok('★ 代課看代課：主責 CB 代課 CA → CA 被占', !!C([B('a','CB','10:00',{substitute_coach_id:'CA'})],'CA',D,M('10:00'),M('11:00'),'x'));
  ok('★ 主責有代課 → 主責那時段沒被占', !C([B('a','CA','10:00',{substitute_coach_id:'CB'})],'CA',D,M('10:00'),M('11:00'),'x'));
  ok('自己那一筆不算', !C([B('x','CA','10:00')],'CA',D,M('10:00'),M('11:00'),'x'));
  ok('別天不算', !C([B('a','CA','10:00',{date:'2027-03-16'})],'CA',D,M('10:00'),M('11:00'),'x'));
  ok('同行第 2 台不算', !C([B('a','CA','10:00',{sibling_of:'z'})],'CA',D,M('10:00'),M('11:00'),'x'));
  ok('過期的待簽約卡位不算（同 bkHoldExpired）', !C([B('a','CA','10:00',{date:'2026-12-01',pending_contract:true,member_id:'m'})],'CA','2026-12-01',M('10:00'),M('11:00'),'x'));
  ok('沒有教練就不判', !C([B('a','CA','10:00')],null,D,M('10:00'),M('11:00'),'x'));
}

console.log('\n取消代課／改代課（bkOrbitSubSet）');
const upd=e=>e.updates.map(u=>u.payload);
{
  const e=mkEnv([B('L','CA','10:00',{substitute_coach_id:'CB'}), B('O','CA','10:00',{venue_unit:'group_1'})]);
  await e.lib.bkOrbitSubSet('L','');
  ok('★★ 取消代課：課回到主責 CA，CA 10:00 已有別堂 → 擋下、不寫', e.updates.length===0 && /主責教練此時段已有其他課程/.test(e.toasts[0]||''), e.toasts);
  const e2=mkEnv([B('L','CA','10:00',{substitute_coach_id:'CB'})]);
  await e2.lib.bkOrbitSubSet('L','');
  ok('★ 取消代課：主責有空 → 只送代課欄位', JSON.stringify(upd(e2))==='[{"substitute_coach_id":null}]', upd(e2));
  const e3=mkEnv([B('L','CA','10:00'), B('O','CC','10:30',{status:'no_show'})]);
  await e3.lib.bkOrbitSubSet('L','CC');
  ok('★ 改由 CC 代課：CC 10:30 那堂未到課仍占 → 擋下', e3.updates.length===0 && /無法代課/.test(e3.toasts[0]||''));
  const e4=mkEnv([B('L','CA','10:00'), B('O','CC','11:00')]);
  await e4.lib.bkOrbitSubSet('L','CC');
  ok('改由 CC 代課：CC 的課在 11:00 相鄰 → 只送代課欄位', JSON.stringify(upd(e4))==='[{"substitute_coach_id":"CC"}]', upd(e4));
  const e5=mkEnv([B('L','CA','10:00')], {dayFail:true});
  await e5.lib.bkOrbitSubSet('L','CC');
  ok('★★ 讀不到當天課表 → 講明無法確認、不寫（不當成空課表）', e5.updates.length===0 && /讀不到當天課表/.test(e5.toasts[0]||''), e5.toasts);
  const e6=mkEnv([B('L','CA','10:00')], {onUpdate:()=>({data:null,error:null})});
  await e6.lib.bkOrbitSubSet('L','CC');
  ok('★ 寫入條件不符（剛被改）→ 講明沒有更換', /剛被變更/.test(e6.toasts[0]||''), e6.toasts);
  const e7=mkEnv([B('L','CA','10:00')]); e7.onUpdate=()=>({data:null,error:{message:'Failed to fetch'},status:0});
  await e7.lib.bkOrbitSubSet('L','CC');
  ok('★ 沒有回覆 → 待確認、只送一次', /待確認/.test(e7.toasts[0]||'') && e7.updates.length===1, e7.toasts);
}

console.log('\n單堂換主責（_bkOrbitOwnerSet）');
{
  const e=mkEnv([B('L','CA','10:00'), B('O','CB','10:00',{venue_unit:'treadmill_1',category:'自主訓練'})]);
  await e.lib._bkOrbitOwnerSet('L','CB');
  ok('★ 換主責成 CB：CB 同時段在別的場地有課 → 擋下', e.updates.length===0 && /已有課程/.test(e.toasts[0]||''));
  const e2=mkEnv([B('L','CA','10:00',{substitute_coach_id:'CB'}), B('O','CB','10:30',{venue_unit:'multi_2'})]);
  await e2.lib._bkOrbitOwnerSet('L','CB');
  ok('換主責成原本的代課：實際教練沒變，不查；只送兩個教練欄位', JSON.stringify(upd(e2))==='[{"coach_id":"CB","substitute_coach_id":null}]', upd(e2));
  const e3=mkEnv([B('L','CA','10:00')], {dayFail:true});
  await e3.lib._bkOrbitOwnerSet('L','CB');
  ok('★ 讀不到當天課表 → 不寫', e3.updates.length===0 && /讀不到當天課表/.test(e3.toasts[0]||''));
}

console.log('\n團課換主責：逐堂（grpCoachOne）');
const G=(id,coach,st,extra)=>B(id,coach,st,Object.assign({category:'小班肌力',venue_unit:'group_1',recurring:true},extra||{}));
{
  const e=mkEnv([G('G1','CC','14:00')]);
  const r=await e.lib.grpCoachOne('G1','CA', e.lib.grpCoachScopeKey(e.db.G1));
  const st=e.updates[0];
  ok('★ 沒撞 → 成功，只送兩個教練欄位', r.r==='ok' && JSON.stringify(st.payload)==='{"coach_id":"CA","substitute_coach_id":null}', r);
  ok('★ 帶條件：原教練、原代課、日期、時間、時長、狀態都要一樣才寫',
     ['date','start_time','duration','status','coach_id'].every(k=>st.filters.some(f=>f[0]==='eq'&&f[1]===k)) && st.filters.some(f=>f[0]==='is'&&f[1]==='substitute_coach_id'), st.filters);
}
{
  const e=mkEnv([G('G1','CC','14:00'), B('A2','CA','14:30',{venue_unit:'multi_2'})]);
  const r=await e.lib.grpCoachOne('G1','CA', e.lib.grpCoachScopeKey(e.db.G1));
  ok('★★ 新主責同時段在訓練架有課 → 尚未送出（撞課）', r.r==='notsent' && /已有課/.test(r.why) && e.updates.length===0, r);
}
{
  const e=mkEnv([G('G1','CC','14:00')], {dayFail:true});
  const r=await e.lib.grpCoachOne('G1','CA', e.lib.grpCoachScopeKey(e.db.G1));
  ok('★★ 讀不到當天課表 → 尚未送出（無法確認），不當成空課表', r.r==='notsent' && /讀不到當天課表/.test(r.why) && e.updates.length===0, r);
}
{
  const e=mkEnv([G('G2','CC','15:00',{substitute_coach_id:'CB'}), B('A3','CA','15:00')]);
  const r=await e.lib.grpCoachOne('G2','CA', e.lib.grpCoachScopeKey(e.db.G2));
  ok('★★ 有其他代課：代課照留、實際教練仍是 CB → 新主責那時段有課也照換（主責與代課分開判斷）',
     r.r==='ok' && e.updates[0].payload.substitute_coach_id==='CB', r);
}
{
  const e=mkEnv([G('G3','CC','17:00',{substitute_coach_id:'CA'})]);
  const r=await e.lib.grpCoachOne('G3','CA', e.lib.grpCoachScopeKey(e.db.G3));
  ok('★★ 新主責就是既有代課 → 清掉重複代課', r.r==='ok' && e.updates[0].payload.substitute_coach_id===null, r);
}
{
  const e=mkEnv([G('G1','CC','14:00')]);
  const key=e.lib.grpCoachScopeKey(e.db.G1);
  e.db.G1.start_time='14:30';
  const r=await e.lib.grpCoachOne('G1','CA', key);
  ok('★ 開視窗後這堂被改過 → 尚未送出', r.r==='notsent' && /已變更/.test(r.why) && e.updates.length===0, r);
}
{
  const e=mkEnv([G('G1','CC','14:00')], {onUpdate:()=>({data:null,error:null})});
  const r=await e.lib.grpCoachOne('G1','CA', e.lib.grpCoachScopeKey(e.db.G1));
  ok('★ 寫入當下條件不符（剛好被改）→ 失敗', r.r==='failed' && /剛被變更/.test(r.why) && e.updates.length===1, r);
}
{
  const e=mkEnv([G('G1','CC','14:00')], {onUpdate:()=>({data:null,error:{message:'BOOKING.TIME_CONFLICT'}})});
  const r=await e.lib.grpCoachOne('G1','CA', e.lib.grpCoachScopeKey(e.db.G1));
  ok('★★ 另一台裝置剛排進去、資料庫擋下 → 失敗', r.r==='failed' && /資料庫確認/.test(r.why) && e.updates.length===1, r);
}
{
  const e=mkEnv([G('G1','CC','14:00')]);
  e.onUpdate=st=>{ e.db.G1=Object.assign({},e.db.G1,st.payload); return {data:null,error:{message:'TypeError: Failed to fetch'},status:0}; };
  const r=await e.lib.grpCoachOne('G1','CA', e.lib.grpCoachScopeKey(e.db.G1));
  ok('★★ 沒有回覆但其實寫進去了 → 仍是待確認（只查原單、不判定）、只送一次', r.r==='unknown' && /查原單目前顯示新教練/.test(r.why) && e.updates.length===1, r);
}
{
  const e=mkEnv([G('G1','CC','14:00')]);
  e.onUpdate=()=>({data:null,error:{message:'TypeError: Failed to fetch'},status:0});
  const r=await e.lib.grpCoachOne('G1','CA', e.lib.grpCoachScopeKey(e.db.G1));
  ok('★★ 沒有回覆也沒寫進去 → 仍是待確認、不重送', r.r==='unknown' && /查原單目前顯示原教練/.test(r.why) && e.updates.length===1, r);
}
{
  const e=mkEnv([G('G1','CC','14:00')]);
  e.onUpdate=()=>({data:null,error:{message:'upstream timeout'},status:504});
  const r=await e.lib.grpCoachOne('G1','CA', e.lib.grpCoachScopeKey(e.db.G1));
  ok('★ 伺服器逾時（504）→ 待確認，不當成失敗', r.r==='unknown', r);
}
{
  const e=mkEnv([G('G1','CC','14:00')], {readFail:true});
  e.onUpdate=()=>{ throw new Error('Failed to fetch'); };
  const r=await e.lib.grpCoachOne('G1','CA', e.lib.grpCoachScopeKey(e.db.G1));
  ok('★ 沒有回覆、查原單也失敗 → 待確認、不重送', r.r==='unknown' && /查原單也失敗/.test(r.why) && e.updates.length===1, r);
}
{
  const e=mkEnv([G('G1','CC','14:00',{status:'cancelled'}), B('A2','CA','14:00')]);
  const r=await e.lib.grpCoachOne('G1','CA', e.lib.grpCoachScopeKey(e.db.G1));
  ok('已取消的那堂不占教練，換主責不查衝堂（同資料庫那一道）', r.r==='ok', r);
}

console.log('\n實際選擇器 → 結果窗（grpCoachPick → grpCoachSet → _grpCoachRun）');
const COACHES=[{id:'A',name:'阿主',status:'active'},{id:'B',name:'阿代',status:'active'},{id:'C',name:'阿三',status:'active'}];
const btns=h=>{ const out={}; h.replace(/<button class="ash-eirow([^"]*)"( onclick="([^"]*)")?><span class="ash-eilb">([^<]*)<\/span>([\s\S]*?)<\/button>/g,(m,cls,_o,on,nm,rest)=>{ out[nm]={off:/ash-ei-off/.test(cls), on:on||'', rest}; }); return out; };
const call=(e,on)=>{ const m=on.match(/^(\w+)\('([^']*)'(?:,'([^']*)')?\)$/); return e.lib[m[1]](m[2],m[3]); };
{
  /* Dot 的實跑案例：原主責 A、代課 B */
  const e=mkEnv([G('G1','A','14:00',{substitute_coach_id:'B'})]); e.coachesTable=COACHES;
  await e.lib.grpCoachPick('G1');
  const h=e.modals.pop(), bt=btns(h);
  ok('★★★ 主責 A 標「目前的主責教練」、不能點', bt['阿主'] && bt['阿主'].off && !bt['阿主'].on && /目前的主責教練/.test(bt['阿主'].rest), bt['阿主']);
  ok('★★★ 代課 B 可以點，標「目前代課・選他會改成主責並清掉代課」', bt['阿代'] && !bt['阿代'].off && /grpCoachSet\('G1','B'\)/.test(bt['阿代'].on) && /目前代課/.test(bt['阿代'].rest), bt['阿代']);
  ok('★ 標題分開寫主責與代課', /主責：阿主　·　代課：阿代/.test(h));
  await call(e, bt['阿代'].on);   // 點 B → 沒有後續系列 → 只換這一堂
  ok('★★★ 點 B → 成功：B 變主責、代課清掉，只送兩個教練欄位', e.db.G1.coach_id==='B' && e.db.G1.substitute_coach_id===null
     && JSON.stringify(upd(e))==='[{"coach_id":"B","substitute_coach_id":null}]' && e.toasts.includes('已更換授課教練'), {row:e.db.G1, toasts:e.toasts});
}
{
  /* 連續系列：G1(本堂) G2 G3 G4；G2 新主責撞課、G3 被改過、G4 沒回覆 → G5 尚未送出 */
  const rows=[G('G1','A','14:00'),G('G2','A','14:00',{date:'2027-03-22'}),G('G3','A','14:00',{date:'2027-03-29'}),
    G('G4','A','14:00',{date:'2027-04-05'}),G('G5','A','14:00',{date:'2027-04-12'}), B('X','C','14:30',{date:'2027-03-22',venue_unit:'multi_1'})];
  const e=mkEnv(rows); e.coachesTable=COACHES;
  e.series={series:[e.db.G2,e.db.G3,e.db.G4,e.db.G5].map(x=>Object.assign({},x)), solo:[]};
  await e.lib.grpCoachPick('G1');
  const bt=btns(e.modals.pop());
  await call(e, bt['阿三'].on);   // 開「後面的課要一起換嗎？」
  ok('連續系列先問要不要一起換', /後面的課要一起換嗎/.test(e.modals[e.modals.length-1]||''));
  e.db.G3.start_time='15:00';   // 視窗開著時被別人改了
  e.onUpdate=st=>{ const id=st.filters.find(f=>f[1]==='id')[2]; if(id==='G4') return {data:null,error:{message:'TypeError: Failed to fetch'},status:0};
    const row=Object.assign({},e.db[id],st.payload); e.db[id]=row; return {data:row,error:null}; };
  const out=await e.lib.grpCoachRunLater();
  const h=e.modals.pop();
  ok('★★★ 結果窗：成功 1・待確認 1・尚未送出 3', /成功 1 堂・待確認 1 堂・尚未送出 3 堂/.test(h), h.slice(0,200));
  ok('★★ 逐堂列：本堂成功、03/22 撞課未送出、03/29 已變更未送出、04/05 待確認、04/12 暫停未送出',
     out.map(o=>o.r).join(',')==='ok,notsent,notsent,unknown,notsent' && /撞課|已有課/.test(out[1].why) && /已變更/.test(out[2].why) && /暫停/.test(out[4].why), out);
  ok('★★ 只送了本堂與 04/05 兩次，沒有重送、後面的沒送', e.updates.length===2);
  ok('★ 每一列標明成功／失敗／待確認／尚未送出', /<b>成功<\/b>/.test(h) && /<b>待確認<\/b>/.test(h) && /<b>尚未送出<\/b>/.test(h));
}

console.log(`\n${pass} 過 / ${fail} 不過`);
process.exit(fail?1:0);
})();
