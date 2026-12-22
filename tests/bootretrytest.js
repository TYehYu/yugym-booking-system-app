/* 2026-12-22 手機驗收 中9：已登入但開 App 時讀不到帳號資料，不再掉回登入頁。
   從 index.html 抽出 bootFindAccount／bootFindAccountRetry 實跑（假的 sb、假計時器）。 */
const fs=require('fs'), vm=require('vm');
const src=fs.readFileSync(process.env.HOME+'/Projects/yugym-booking-system-app/index.html','utf8');
let pass=0,fail=0;
const ok=(n,c,x)=>{ if(c){pass++;console.log('  ✓ '+n);} else {fail++;console.log('  ✗ '+n+(x!==undefined?'  → '+JSON.stringify(x):''));} };
const a=src.indexOf('const BOOT_RETRY_WAITS='), b=src.indexOf('function bootYugym(){');
ok('找得到重試那一段（在 bootYugym 前面）', a>0 && b>a);
const mod=src.slice(a,b).replace(/^const |^let /gm,'var ');
function sandbox(plan){   // plan: 每次查詢的結果序列 'fail' | 'emp' | 'mem' | 'none'
  const timers=[]; let card=null; const calls=[]; let signedOut=false;
  const q=t=>({ select(){return this;}, eq(){return this;}, async maybeSingle(){ const k=plan.shift()||'none'; calls.push(t+':'+k);
    if(k==='fail') return {data:null,error:{message:'TypeError: Failed to fetch'}};
    if(k==='emp'&&t==='employees') return {data:{id:'E1',role:'coach'},error:null};
    if(k==='mem'&&t==='members') return {data:{id:'M1'},error:null};
    return {data:null,error:null}; } });
  const ctx={ console:{warn(){},log(){}}, sb:{from:q, auth:{signOut:async()=>{ signedOut=true; return {}; }}},
    setTimeout:(f,ms)=>{ timers.push({f,ms}); return timers.length; }, clearTimeout(){},
    window:{addEventListener(t,f){ ctx._online=f; }},
    document:{ getElementById:id=>id==='boot-retry'?card:null, body:{ appendChild(el){ card=el; } },
      createElement:()=>({ setAttribute(){}, remove(){ card=null; }, set innerHTML(h){ this._h=h; }, get innerHTML(){ return this._h; } }) } };
  vm.createContext(ctx); vm.runInContext(mod,ctx);
  ctx.timers=timers; ctx.calls=calls; ctx.card=()=>card; ctx.signedOut=()=>signedOut;
  ctx.tick=async()=>{ const t=timers.shift(); if(t) await t.f(); await new Promise(r=>setImmediate(r)); };
  return ctx;
}
const flush=()=>new Promise(r=>setImmediate(r));
(async()=>{
  console.log('① 讀取失敗 vs 真的沒有帳號');
  { const s=sandbox(['emp']); const r=await s.bootFindAccount('u'); ok('員工：直接回員工', r&&r.kind==='emp'); }
  { const s=sandbox(['none','mem']); const r=await s.bootFindAccount('u'); ok('會員：員工查無 → 查會員', r&&r.kind==='mem'); }
  { const s=sandbox(['none','none']); const r=await s.bootFindAccount('u'); ok('兩張都查無：null（照舊停登入頁）', r===null); }
  { const s=sandbox(['fail']); let err=null; try{ await s.bootFindAccount('u'); }catch(e){ err=e; } ok('★ 查詢失敗：丟錯，不再當成查無此人', !!err); }
  { const s=sandbox(['none','fail']); let err=null; try{ await s.bootFindAccount('u'); }catch(e){ err=e; } ok('★ 會員那張失敗也一樣', !!err); }

  console.log('\n② 自動重試');
  { const s=sandbox(['fail','fail','emp']); let got='pending'; s.bootFindAccountRetry('u').then(v=>got=v); await flush();
    ok('第 1 次失敗：蓋「連線不穩，正在重試」', s.card() && /連線不穩/.test(s.card().innerHTML));
    ok('　　等 1 秒再試', s.timers[0] && s.timers[0].ms===1000);
    await s.tick(); ok('第 2 次失敗：等 2 秒', s.timers[0] && s.timers[0].ms===2000 && /第 2 次/.test(s.card().innerHTML));
    await s.tick(); await flush(); ok('第 3 次成功：回員工、卡片收掉', got && got.kind==='emp' && !s.card()); }
  { const s=sandbox(['fail','fail','fail','fail','fail']); let got='pending'; s.bootFindAccountRetry('u').then(v=>got=v); await flush();
    ok('等待時間 1／2／4／8 秒', JSON.stringify(s.timers.map(t=>t.ms))==='[1000]');
    const waits=[1000]; for(let i=0;i<4;i++){ await s.tick(); if(s.timers[0]) waits.push(s.timers[0].ms); }
    ok('　　依序', JSON.stringify(waits)==='[1000,2000,4000,8000]', waits);
    ok('★ 5 次都失敗：停下來顯示「重試」和「改用其他帳號登入」，不自己掉回登入頁', got==='pending' && /暫時讀不到/.test(s.card().innerHTML) && /bootRetryNow\(\)/.test(s.card().innerHTML) && /bootRetryOtherAccount\(\)/.test(s.card().innerHTML));
    ok('　　網路錯誤寫成中文', /連不上伺服器/.test(s.card().innerHTML) && !/Failed to fetch/.test(s.card().innerHTML));
    ok('　　不再排自動重試', s.timers.length===0); }
  { const s=sandbox(['fail','fail','fail','fail','fail','fail','emp']); let got='pending'; s.bootFindAccountRetry('u').then(v=>got=v); await flush();
    for(let i=0;i<4;i++) await s.tick();
    s.bootRetryNow(); await flush(); ok('按重試又失敗：馬上回到「暫時讀不到」，不重跑 15 秒', /暫時讀不到/.test(s.card().innerHTML) && s.timers.length===0);
    s.bootRetryNow(); await flush(); ok('再按一次成功：進系統', got && got.kind==='emp' && !s.card()); }
  { const s=sandbox(['fail','emp']); let got='pending'; s.bootFindAccountRetry('u').then(v=>got=v); await flush();
    s._online(); await flush(); ok('網路恢復（online）：不等計時器，立刻再試', got && got.kind==='emp'); }
  { const s=sandbox(['fail']); let got='pending'; s.bootFindAccountRetry('u').then(v=>got=v); await flush();
    await s.bootRetryOtherAccount(); await flush(); ok('改用其他帳號：登出本機 session、回登入流程（null）', got===null && s.signedOut() && !s.card()); }

  console.log('\n③ 接線');
  ok('bootYugym 有 session 時改走 bootFindAccountRetry（不再直接讀 .data）',
    /const _acct=await bootFindAccountRetry\(uid\);\n\s*let c=_acct&&_acct\.kind==='emp'\?_acct\.row:null;/.test(src)
    && /let mm=_acct&&_acct\.kind==='mem'\?_acct\.row:null;/.test(src)
    && !/let c=\(await sb\.from\('employees'\)\.select\('\*'\)\.eq\('auth_id',uid\)\.maybeSingle\(\)\)\.data;/.test(src));
  ok('重試鈕 ≥44px、森林綠白字', /#boot-retry \.br-btn\{[^}]*min-height:48px;[^}]*background:#003d32;color:#fff;/.test(src));
  console.log(`\n${pass} 過 / ${fail} 失敗`); process.exit(fail?1:0);
})();
