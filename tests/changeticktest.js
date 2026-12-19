/* 輕量變動檢查 fn_change_tick（2026-12-19 資料庫健檢）
   tableSigs 與 remoteSigChanged 先問 fn_change_tick（只看 change_log），沒變就不打很重的
   fn_table_sigs／fn_change_sig。真函式一律由 index.html 逐字抽出，只 stub sb.rpc。
   執行：node tests/changeticktest.js（在 repo 根目錄） */
const fs=require('fs'), path=require('path');
const src=fs.readFileSync(path.join(__dirname,'..','index.html'),'utf8');
const grabFn=n=>{const i=src.indexOf('function '+n+'(');if(i<0)return'';let d=0;for(let k=src.indexOf('{',i);k<src.length;k++){if(src[k]==='{')d++;else if(src[k]==='}'){d--;if(!d)return src.slice(i,k+1);}}return'';};
let pass=0, fail=0;
const ok=(name,cond,extra)=>{ if(cond){pass++;console.log('  ✓ '+name);} else {fail++;console.log('  ✗ '+name+(extra!==undefined?'  → '+JSON.stringify(extra):''));} };

function makeEnv(){
  const st={tick:'1:10', missing:false, chg:'A', calls:[]};
  const sb={rpc:async(n)=>{ st.calls.push(n);
    if(n==='fn_change_tick') return st.missing?{data:null,error:{code:'PGRST202'}}:{data:st.tick,error:null};
    if(n==='fn_table_sigs') return {data:{bookings:'s'+st.tick,_log:'t'},error:null};
    if(n==='fn_change_sig') return {data:st.chg,error:null}; }};
  const window={_dbStat:[],_remoteSig:null};
  const code=['let _sigPromise=null,_sigAt=0,_tickPromise=null,_tickAt=0,_tickOff=false,_sigsCache=null,_sigsTick=null,_rsTick=null;',
    "let _sigWarned='';", grabFn('changeTick'), grabFn('tableSigs'), 'async '+grabFn('remoteSigChanged'),
    'function reset(){ _sigPromise=null; _tickPromise=null; }'].join('\n');
  const api=new Function('sb','window','console', code+'\nreturn {tableSigs,remoteSigChanged,reset};')(sb,window,{warn(){}});
  return {api,st,window};
}
const take=st=>{ const c=st.calls.join(','); st.calls=[]; return c; };

(async()=>{
console.log('① 表簽章 tableSigs');
{ const {api,st}=makeEnv();
  let r=await api.tableSigs();
  ok('★ 第一次：先問 tick，再打 fn_table_sigs', take(st)==='fn_change_tick,fn_table_sigs' && r.bookings==='s1:10');
  api.reset(); r=await api.tableSigs();
  ok('★★ tick 沒變：不打 fn_table_sigs，沿用上一次的簽章', take(st)==='fn_change_tick' && r.bookings==='s1:10');
  r.bookings='被改掉'; api.reset(); r=await api.tableSigs();
  ok('　　回傳的是複本（呼叫端改了不影響快取）', r.bookings==='s1:10'); take(st);
  st.tick='2:30'; api.reset(); r=await api.tableSigs();
  ok('★ tick 變了：重打 fn_table_sigs', take(st)==='fn_change_tick,fn_table_sigs' && r.bookings==='s2:30');
}
console.log('② 儀表板背景更新 remoteSigChanged');
{ const {api,st,window}=makeEnv();
  ok('★ 第一次只記錄基準', (await api.remoteSigChanged())===false && take(st)==='fn_change_tick,fn_change_sig');
  api.reset();
  ok('★★ tick 沒變：不打 fn_change_sig', (await api.remoteSigChanged())===false && take(st)==='fn_change_tick');
  st.tick='3:40'; api.reset();
  ok('　　tick 變了但簽章一樣：不算有變', (await api.remoteSigChanged())===false && take(st)==='fn_change_tick,fn_change_sig');
  st.tick='4:50'; st.chg='B'; api.reset();
  ok('★ tick 與簽章都變：回報有變', (await api.remoteSigChanged())===true);  take(st);
  window._remoteSig=null; api.reset();
  ok('　　手動重新整理（基準清空）後一定重打 fn_change_sig', (await api.remoteSigChanged())===false && take(st)==='fn_change_tick,fn_change_sig');
}
console.log('③ 資料庫還沒有 fn_change_tick → 退回舊做法');
{ const {api,st}=makeEnv(); st.missing=true;
  let r=await api.tableSigs();
  ok('★ 照樣打 fn_table_sigs', take(st)==='fn_change_tick,fn_table_sigs' && r && r.bookings);
  api.reset(); await api.tableSigs();
  ok('　　之後不再問 fn_change_tick，每次都打 fn_table_sigs', take(st)==='fn_table_sigs');
  ok('　　remoteSigChanged 也照舊打 fn_change_sig', (await api.remoteSigChanged())===false && take(st)==='fn_change_sig');
}
console.log((fail?'✗ ':'✓ ')+pass+' 通過 / '+fail+' 失敗');
process.exit(fail?1:0);
})();
