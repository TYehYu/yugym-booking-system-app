/* 店休與展延（2026-12-21 使用者需求：休館批次展延）
   入口只留一個：桌機「班表 → 店休與展延」、手機右上選單；行事曆的〔臨時停課〕併進來。
   這支測前端：入口誰看得到、預覽→確認的順序、送出沒回應時只查不重送。
   後端（權限重查、每場只延一次、併發、邊界、兩場連鎖）在
   docs/closure-extension/local/run.sh 用本機隔離資料庫驗。 */
const fs=require('fs');
const src=fs.readFileSync(process.env.HOME+'/Projects/yugym-booking-system-app/index.html','utf8');
let pass=0,fail=0;
const ok=(n,c,x)=>{ if(c){pass++;console.log('  ✓ '+n);} else {fail++;console.log('  ✗ '+n+(x!==undefined?'  → '+JSON.stringify(x):''));} };
const eq=(n,a,e)=>ok(n,JSON.stringify(a)===JSON.stringify(e),`得到 ${JSON.stringify(a)}，預期 ${JSON.stringify(e)}`);
/* 從 index.html 抽出一支函式的原始碼（大括號配對） */
function fnSrc(name, prefix){
  const head=(prefix||'')+name;
  const i=src.indexOf(head); if(i<0) throw new Error('找不到 '+name);
  let j=src.indexOf('{', i), d=0, k=j, q=null;
  for(; k<src.length; k++){
    const c=src[k];
    if(q){ if(c==='\\'){k++;continue;} if(c===q) q=null; continue; }
    if(c==='"'||c==="'"||c==='`'){ q=c; continue; }
    if(c==='{') d++; else if(c==='}'){ d--; if(!d) break; }
  }
  return src.slice(i, k+1);
}

console.log('① 桌機：班表裡多一項，櫃檯看不到');
{
  const m=src.match(/\{key:'g_supervisor'[\s\S]*?\]\},/);
  ok('★★★ 店休與展延掛在「班表」群組，標 mgr:true', m && /\{label:'店休與展延', page:'closure_ext', mgr:true\}/.test(m[0]));
  /* 實跑 visibleGroups 的班表過濾 */
  const vg=new Function('ADMIN_NAV2','SESSION','wpEnabled', fnSrc('visibleGroups','function ')+'; return visibleGroups();');
  const NAV2=[{key:'g_supervisor',label:'班表',sup:true,fd:true,sub:[
    {label:'排班表',page:'coach_shifts',fd:true},{label:'教練值班時段',page:'coach_duty_week',fd:true},
    {label:'留停待核事項',page:'hr08_review',mgr:true},{label:'店休與展延',page:'closure_ext',mgr:true}]}];
  const pages=s=>{ const g=vg(NAV2,s,()=>true).find(x=>x.key==='g_supervisor'); return g?g.sub.map(x=>x.page):[]; };
  ok('★★★ 主管看得到', pages({role:'coach',is_manager:true}).includes('closure_ext'));
  ok('★★★ 管理員看得到', pages({role:'admin'}).includes('closure_ext'));
  ok('★★★ 櫃檯看不到（班表仍在，只是沒有這一項）', !pages({role:'front_desk'}).includes('closure_ext') && pages({role:'front_desk'}).includes('coach_shifts'));
  eq('★★ 一般教練連班表都沒有', pages({role:'coach',is_manager:false}), []);
}

console.log('\n② 手機：右上選單，只給主管以上，桌機不重複');
{
  ok('★★★ 選單有這一項，預設藏起來', /<button class="tb-acct-item" id="acct-closure" onclick="closeAcctMenu\(\);navTo\('closure_ext'\)" style="display:none;">/.test(src));
  ok('★★★ 只有主管以上＋手機版才顯示', /_clx\.style\.display=\(isManagerUp\(\) && typeof isMobileLayout==='function' && isMobileLayout\(\)\)\?'':'none';/.test(src));
  ok('★★ 不加底部分頁', !/key:'closure_ext'/.test(src.match(/const (COACH|ADMIN)_BOTTOM_NAV=\[[\s\S]*?\];/g).join('')));
}

console.log('\n③ 臨時停課：原入口保留；先取消、全部成功才記成一場（Dot 複驗）');
{
  ok('★★★ 行事曆原入口保留（只有主管以上）', /const _cdayBtn=\(typeof isManagerUp==='function' && isManagerUp\(\)\)/.test(src));
  ok('★★★ 店休與展延頁也開得到同一個視窗', /onclick="openCloseDayModal\(\)">臨時停課<\/button>/.test(fnSrc('PAGES.closure_ext=async function')));
  ok('★★★ 臨時停課自己不再延票（改由同一套預覽／確認）', /const doExt=false, days=0;/.test(src));
  const run=fnSrc('_cdayRun','async function ');
  const iCancel=run.indexOf("await cancelBooking(b.id,'force',{silent:true});"), iSave=run.indexOf("fn_closure_save");
  ok('★★★ 先取消課，之後才記停課紀錄', iCancel>0 && iSave>iCancel);
  ok('★★★ 有一堂取消失敗就不記（沒有紀錄就不能展延）', /if\(!bad && ok>0\)\{\s*try\{\s*const _r=await clxRpc\('fn_closure_save'/.test(run));
  ok('★★ 記上了才接展延預覽，否則留在原頁', /if\(_clxId\)\{ navTo\('closure_ext'\); setTimeout/.test(run) && /else navTo\(CUR_PAGE\);/.test(run));
  ok('★★ 預覽遇到那天還有課沒取消：確認鈕停用', /blk\|\|inc\|\|!total\?'disabled/.test(src));
}

console.log('\n④ 確認：帶預覽的 hash；沒回應只查不重送');
{
  const store={};
  const mk=(rpcImpl)=>{
    const calls=[]; const log=[];
    const env={
      sb:{rpc:async(fn,args)=>{ calls.push([fn,args]); return rpcImpl(fn,args,calls.length); }},
      sessionStorage:{getItem:k=>store[k]??null,setItem:(k,v)=>{store[k]=v;},removeItem:k=>{delete store[k];}},
      crypto:{randomUUID:()=>'op-'+(calls.length+1)},
      document:{getElementById:()=>null},
      showToast:t=>log.push(['toast',t]), closeModal:()=>log.push(['close']), navTo:p=>log.push(['nav',p]),
      showModal:h=>log.push(['modal',h]), dbCacheClear:()=>{}, clxOpenPreview:id=>log.push(['preview',id]),
    };
    const code=['CLX_OP_KEY','clxErrCode','clxErrText','clxRpc','clxPending','clxSetPending','clxConfirm','clxDone','clxNoResponse','clxCheckPending']
      .map(n=>n==='CLX_OP_KEY'?"const CLX_OP_KEY='clx_pending_op';":fnSrc(n, /^clx(Rpc|Confirm|CheckPending)$/.test(n)?'async function ':'function ')).join('\n');
    const f=new Function(...Object.keys(env),'window', code+'; return {clxConfirm,clxCheckPending,clxPending};');
    const w={_clxPrev:{id:'CL-1',hash:'H1',title:'員工旅遊',total:3}};
    return {api:f(...Object.values(env), w), calls, log, w};
  };
  (async()=>{
    /* 正常確認：一次呼叫、帶 hash 與 op */
    let t=mk((fn)=>({data:{ok:true,course:2,self_batch:1}}));
    await t.api.clxConfirm();
    eq('★★★ 確認只呼叫一次 fn_closure_confirm，帶預覽 hash', t.calls.map(c=>[c[0],c[1].p_hash]), [['fn_closure_confirm','H1']]);
    ok('★★ 成功後清掉待查操作', t.api.clxPending()===null);
    /* 斷線：不知道有沒有寫入 → 不重送，留著 op，只能查 */
    t=mk((fn)=>{ throw new TypeError('Failed to fetch'); });
    await t.api.clxConfirm();
    eq('★★★ 沒回應時沒有自動重送', t.calls.length, 1);
    const pend=t.api.clxPending();
    ok('★★★ 留著同一個 op 等查詢', pend && pend.op===t.calls[0][1].p_op_id, pend);
    ok('★★ 顯示「沒有收到回應」', t.log.some(x=>x[0]==='modal' && /沒有收到回應/.test(x[1])));
    /* 有待查時再按確認 → 擋下，不送 */
    const t2=mk(()=>({data:{}}));
    await t2.api.clxConfirm();
    eq('★★★ 待查還沒清，再按確認不會送', t2.calls.length, 0);
    /* 查詢：用原 op 呼叫 fn_closure_op_result */
    const t3=mk((fn)=>({data:{found:true,result:{ok:true,course:2,self_batch:1}}}));
    await t3.api.clxCheckPending();
    eq('★★★ 查詢走 fn_closure_op_result、同一個 op', t3.calls.map(c=>[c[0],c[1].p_op_id]), [['fn_closure_op_result',pend.op]]);
    ok('★★ 查到就清掉待查', t3.api.clxPending()===null);
    /* 後端明確拒絕（STALE）：沒有寫入 → 清掉、重新預覽 */
    const t4=mk(()=>({error:{message:'CLOSURE.STALE'}}));
    await t4.api.clxConfirm();
    ok('★★★ 名單或權限變了 → 重新核對，不留待查', t4.api.clxPending()===null && t4.log.some(x=>x[0]==='preview'));
    const t5=mk(()=>({error:{message:'CLOSURE.FORBIDDEN'}}));
    await t5.api.clxConfirm();
    ok('★★★ 已停用主管：顯示沒有權限', t5.log.some(x=>x[0]==='toast' && /沒有權限/.test(x[1])));
  })().then(()=>{
    console.log(`\n${fail?'✗':'✓'} ${pass} 通過 / ${fail} 失敗`);
    process.exit(fail?1:0);
  });
}
