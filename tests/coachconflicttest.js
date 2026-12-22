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
      select(){ if(st.mode==='update'){ return { maybeSingle:async()=>{ env.updates.push(st); return env.onUpdate(st); } }; } return b; },
      update(p){ st.mode='update'; st.payload=p; return b; },
      eq(k,v){ st.filters.push(['eq',k,v]); return b; },
      is(k,v){ st.filters.push(['is',k,v]); return b; },
      then(res,rej){ return Promise.resolve({data:env.dayRows.filter(x=>x.date===(st.filters.find(f=>f[1]==='date')||[])[2]),error:null}).then(res,rej); }
    };
    return b;
  } };
}
function load(env){
  const code=[g('function coachSlotClash(','\n}'), g('async function coachDayRows(','\n}'),
    g('function grpCoachScopeKey(','\n}'), g('function grpCoachNextSub(','\n}'),
    g('async function grpCoachCondUpdate(','\n}'), g('async function grpCoachOne(','\n}'),
    g('async function bkOrbitSubSet(','\n}'), g('async function _bkOrbitOwnerSet(','\n}')].join('\n');
  return new Function('sb','tbl','dbGetAll','dbGet','dbPut','dbCacheApply','mchgNotify','timeToMin','showToast','collapseBkCard','navTo','CUR_PAGE','bkCanSub','closeModal','bkHoldExpired',
    code+'\nreturn {coachSlotClash,coachDayRows,grpCoachScopeKey,grpCoachNextSub,grpCoachOne,bkOrbitSubSet,_bkOrbitOwnerSet};')(
    env.sb, t=>t, async()=>env.dayRows, env.dbGet, async(s,o)=>{env.puts.push(o);}, ()=>{}, ()=>{}, timeToMin,
    m=>env.toasts.push(m), ()=>{}, ()=>{}, 'x', ()=>true, ()=>{},
    b=>!!(b&&b.pending_contract&&!b.ticket_id&&!b.contract_id&&b.member_id&&b.status!=='cancelled'&&String(b.date||'')<'2026-12-22'));
}
function mkEnv(rows, opts){
  const env={dayRows:rows.map(r=>Object.assign({},r)), updates:[], puts:[], toasts:[], reads:0};
  env.db=Object.fromEntries(env.dayRows.map(r=>[r.id,Object.assign({},r)]));
  env.dbGet=async(s,id)=>{ env.reads++; if(opts&&opts.readFail&&env.reads>1) throw new Error('offline'); return env.db[id]?Object.assign({},env.db[id]):null; };
  env.onUpdate=(opts&&opts.onUpdate)||(st=>{ const id=st.filters.find(f=>f[1]==='id')[2]; const row=Object.assign({},env.db[id],st.payload); env.db[id]=row; return {data:row,error:null}; });
  env.sb=mkSb(env);
  env.lib=load(env);
  return env;
}

console.log('原始碼');
const vb=g('async function validateBooking(','\n}');
ok('★ validateBooking 的教練衝堂改呼叫 coachSlotClash', /coachSlotClash\(sameDay, actingCoach, date, ns, ne, bk\.id\)/.test(vb));
ok('★ 代課 bkOrbitSubSet 改呼叫 coachSlotClash＋當天最新課表', /coachSlotClash\(await coachDayRows\(b\.date\)/.test(g('async function bkOrbitSubSet(','\n}')));
ok('★ 單堂換主責 _bkOrbitOwnerSet 同一支', /coachSlotClash\(await coachDayRows\(b\.date\)/.test(g('async function _bkOrbitOwnerSet(','\n}')));
ok('★ 團課換主責 grpCoachOne 同一支', /coachSlotClash\(await coachDayRows\(x\.date\)/.test(g('async function grpCoachOne(','\n}')));
ok('★ 舊的三份各自比對（x.substitute_coach_id||x.coach_id)!==cid）已移除', !/\(x\.substitute_coach_id\|\|x\.coach_id\)!==cid\) return false;/.test(src));
ok('dbFriendlyError 認得資料庫擋下的 BOOKING.TIME_CONFLICT', /else if\(\/BOOKING\\\.TIME_CONFLICT\/\.test\(raw\)\)/.test(src));
ok('團課換主責不碰票券、名單、簽到：只送 coach_id／substitute_coach_id', /\.update\(\{coach_id:cid, substitute_coach_id:newSub\}\)/.test(g('async function grpCoachCondUpdate(','\n}')));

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
{
  const e=mkEnv([B('L','CA','10:00',{substitute_coach_id:'CB'}), B('O','CA','10:00',{venue_unit:'group_1'})]);
  await e.lib.bkOrbitSubSet('L','');
  ok('★★ 取消代課：課回到主責 CA，CA 10:00 已有別堂 → 擋下、不寫', e.puts.length===0 && /主責教練此時段已有其他課程/.test(e.toasts[0]||''), e.toasts);
  const e2=mkEnv([B('L','CA','10:00',{substitute_coach_id:'CB'})]);
  await e2.lib.bkOrbitSubSet('L','');
  ok('取消代課：主責有空 → 寫入', e2.puts.length===1 && e2.puts[0].substitute_coach_id===null);
  const e3=mkEnv([B('L','CA','10:00'), B('O','CC','10:30',{status:'no_show'})]);
  await e3.lib.bkOrbitSubSet('L','CC');
  ok('★ 改由 CC 代課：CC 10:30 那堂未到課仍占 → 擋下', e3.puts.length===0 && /無法代課/.test(e3.toasts[0]||''));
  const e4=mkEnv([B('L','CA','10:00'), B('O','CC','11:00')]);
  await e4.lib.bkOrbitSubSet('L','CC');
  ok('改由 CC 代課：CC 的課在 11:00 相鄰 → 寫入', e4.puts.length===1 && e4.puts[0].substitute_coach_id==='CC');
}

console.log('\n單堂換主責（_bkOrbitOwnerSet）');
{
  const e=mkEnv([B('L','CA','10:00'), B('O','CB','10:00',{venue_unit:'treadmill_1',category:'自主訓練'})]);
  await e.lib._bkOrbitOwnerSet('L','CB');
  ok('★ 換主責成 CB：CB 同時段在別的場地有課 → 擋下', e.puts.length===0 && /已有課程/.test(e.toasts[0]||''));
  const e2=mkEnv([B('L','CA','10:00',{substitute_coach_id:'CB'})]);
  await e2.lib._bkOrbitOwnerSet('L','CB');
  ok('換主責成原本的代課：實際教練沒變，不查、清掉代課', e2.puts.length===1 && e2.puts[0].coach_id==='CB' && e2.puts[0].substitute_coach_id===null);
}

console.log('\n團課換主責：逐堂（grpCoachOne）');
const G=(id,coach,st,extra)=>B(id,coach,st,Object.assign({category:'小班肌力',venue_unit:'group_1',recurring:true},extra||{}));
{
  const e=mkEnv([G('G1','CC','14:00')]);
  const r=await e.lib.grpCoachOne('G1','CA', e.lib.grpCoachScopeKey(e.db.G1));
  const st=e.updates[0];
  ok('★ 沒撞 → 已換，只送兩個教練欄位', r.r==='ok' && JSON.stringify(st.payload)==='{"coach_id":"CA","substitute_coach_id":null}', r);
  ok('★ 帶條件：原教練、原代課、日期、時間、時長、狀態都要一樣才寫',
     ['date','start_time','duration','status','coach_id'].every(k=>st.filters.some(f=>f[0]==='eq'&&f[1]===k)) && st.filters.some(f=>f[0]==='is'&&f[1]==='substitute_coach_id'), st.filters);
}
{
  const e=mkEnv([G('G1','CC','14:00'), B('A2','CA','14:30',{venue_unit:'multi_2'})]);
  const r=await e.lib.grpCoachOne('G1','CA', e.lib.grpCoachScopeKey(e.db.G1));
  ok('★★ 新主責同時段在訓練架有課 → 撞課未換、沒有送出', r.r==='clash' && e.updates.length===0, r);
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
  e.db.G1.start_time='14:30';   // 開視窗之後被別人改了時間
  const r=await e.lib.grpCoachOne('G1','CA', key);
  ok('★ 開視窗後這堂被改過 → 資料已變更、沒有送出', r.r==='changed' && e.updates.length===0, r);
}
{
  const e=mkEnv([G('G1','CC','14:00')], {onUpdate:()=>({data:null,error:null})});
  const r=await e.lib.grpCoachOne('G1','CA', e.lib.grpCoachScopeKey(e.db.G1));
  ok('★ 寫入當下條件不符（剛好被改）→ 資料已變更', r.r==='changed' && e.updates.length===1, r);
}
{
  const e=mkEnv([G('G1','CC','14:00')], {onUpdate:()=>({data:null,error:{message:'BOOKING.TIME_CONFLICT'}})});
  const r=await e.lib.grpCoachOne('G1','CA', e.lib.grpCoachScopeKey(e.db.G1));
  ok('★★ 另一台裝置剛排進去、資料庫擋下 → 撞課未換', r.r==='clash' && e.updates.length===1, r);
}
{
  const e=mkEnv([G('G1','CC','14:00')]);
  e.onUpdate=st=>{ const id='G1'; e.db[id]=Object.assign({},e.db[id],st.payload); throw new Error('Failed to fetch'); };
  const r=await e.lib.grpCoachOne('G1','CA', e.lib.grpCoachScopeKey(e.db.G1));
  ok('★★ 失聯但其實寫進去了 → 查回確認算已換、只送一次', r.r==='ok' && /查回確認/.test(r.why) && e.updates.length===1, r);
}
{
  const e=mkEnv([G('G1','CC','14:00')]);
  e.onUpdate=()=>{ throw new Error('Failed to fetch'); };
  const r=await e.lib.grpCoachOne('G1','CA', e.lib.grpCoachScopeKey(e.db.G1));
  ok('★★ 失聯而且沒寫進去 → 查回確認沒更換、不重送', r.r==='changed' && /未重送/.test(r.why) && e.updates.length===1, r);
}
{
  const e=mkEnv([G('G1','CC','14:00')], {readFail:true});
  e.onUpdate=()=>{ throw new Error('Failed to fetch'); };
  const r=await e.lib.grpCoachOne('G1','CA', e.lib.grpCoachScopeKey(e.db.G1));
  ok('★ 失聯、查回也失敗 → 待確認、不重送', r.r==='unknown' && /未重送/.test(r.why) && e.updates.length===1, r);
}
{
  const e=mkEnv([G('G1','CC','14:00',{status:'cancelled'}), B('A2','CA','14:00')]);
  const r=await e.lib.grpCoachOne('G1','CA', e.lib.grpCoachScopeKey(e.db.G1));
  ok('已取消的那堂不占教練，換主責不查衝堂（同資料庫那一道）', r.r==='ok', r);
}

console.log('\n逐堂結果（_grpCoachRun 原始碼）');
const run=g('async function _grpCoachRun(','\n}');
ok('★ 逐堂呼叫 grpCoachOne、每堂各自比對開視窗時的樣子', /grpCoachOne\(bid, cid, snap\[bid\]\)/.test(run));
ok('★ 結果視窗逐堂列出日期與原因', /out\.map\(function\(o\)/.test(run) && /撞課未換/.test(run) && /待確認/.test(run));
ok('開視窗時記下本堂與後續每堂的樣子', /window\._grpCoSnap\[x\.id\]=grpCoachScopeKey\(x\)/.test(src));

console.log(`\n${pass} 過 / ${fail} 不過`);
process.exit(fail?1:0);
})();
