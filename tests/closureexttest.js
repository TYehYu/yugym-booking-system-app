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

console.log('\n③ 臨時停課這一輪照舊（Dot 第二次複驗：先獨立驗收店休＋展延）');
{
  const fs2=require('child_process');
  let master='';
  try{ master=fs2.execSync('git show origin/master:index.html',{cwd:process.env.HOME+'/Projects/yugym-booking-system-app',maxBuffer:64<<20}).toString(); }catch(_){}
  const pick=(s,h)=>{ const i=s.indexOf(h); if(i<0) return null; const j=s.indexOf('\nasync function ',i+h.length); return s.slice(i, j<0?i+20000:j); };
  if(master){
    for(const h of ['async function openCloseDayModal(','async function cdayRun(']){
      ok('★★★ '+h.replace('async function ','').replace('(','')+' 跟 master 一字不差', pick(src,h)===pick(master,h));
    }
    /* _cdayRun：取消那一圈、LINE 那一段跟 master 一字不差；中間的展延（Dot 第四、五次）與 App 通知名單（Dot 第六次）有改 */
    const runB=pick(src,'async function _cdayRun('), runM=pick(master,'async function _cdayRun(');
    const head=(x,end)=>x.slice(0,x.indexOf(end));
    ok('★★★ _cdayRun 取消那一圈跟 master 一字不差',
       head(runB,'  /* Dot 第六次複驗：之後的展延與通知只算')===head(runM,'  let ext=0, extSkip=0'));
    const lineSeg=x=>x.slice(x.indexOf('    /* 真的發 LINE'), x.indexOf('  dbCacheClear(['));
    ok('★★★ _cdayRun 發 LINE 那一段跟 master 一字不差（名單與展延那一句由 line-closeday 自己判斷）', lineSeg(runB)===lineSeg(runM) && lineSeg(runB).length>200);
  } else ok('（讀不到 origin/master，略過逐字比對）', true);
  ok('★★★ 店休與展延頁沒有臨時停課鈕（入口之後再合）', !/openCloseDayModal/.test(fnSrc('PAGES.closure_ext=async function')));
}

console.log('\n⑤ 共用防重：兩條路都走後端同一張防重表（Dot 第四次複驗）');
{
  const mig=require('fs').readFileSync(process.env.HOME+'/Projects/yugym-booking-system-app/docs/migrations/20261221_closure_extension.sql','utf8');
  ok('★★★ 臨時停課展延呼叫 fn_cday_extend', /clxRpc\('fn_cday_extend'/.test(fnSrc('_cdayRun','async function ')));
  ok('★★★ 前端不再自己改效期', !/t\.expire_date=to;/.test(fnSrc('_cdayRun','async function ')));
  ok('★★★ 店休確認先佔防重再改效期', /insert into closure_day_marks\(ticket_id, day, source, closure_id\)[\s\S]*?update member_tickets\s+set expire_date = r\.to_date/.test(mig));
  ok('★★ 防重表主鍵＝一張票一天', /primary key \(ticket_id, day\)/.test(mig));
  /* Dot 第五次複驗：兩個入口鎖定順序一致（先鎖票、照 id 由小到大，再佔防重），不會互等 */
  const cd=mig.slice(mig.indexOf('create or replace function public.fn_cday_extend'), mig.indexOf('create or replace function public.fn_closure_backfill_marks'));
  ok('★★★ 臨時停課：先鎖票再佔防重', cd.indexOf('from member_tickets where id = v_tid for update') >= 0
     && cd.indexOf('from member_tickets where id = v_tid for update') < cd.indexOf('insert into closure_day_marks'));
  ok('★★★ 臨時停課：票照 id 由小到大', /from unnest\(p_ticket_ids\) x where x is not null and x <> '' order by 1 loop/.test(cd));
  ok('★★★ 店休確認：票照 id 由小到大一次鎖完，才佔防重', /order by mt\.id for update;[\s\S]*?insert into closure_day_marks\(ticket_id, day, source, closure_id\)/.test(mig));
  ok('★★★ 臨時停課：後端確認票屬於那天被停掉的課（ticket_id 或團課 seat_tickets）', /b\.ticket_id = v_tid[\s\S]*?jsonb_each_text\(b\.seat_tickets\)/.test(cd));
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

    console.log('\n⑥ 臨時停課通知只講確認停掉的課；沒逐張確認展延就不寫效期延長（Dot 第六次複驗）');
    {
      /* 判斷本身：前端（App）與 line-closeday（LINE）兩份要一樣 */
      const feFn=new Function(fnSrc('cdayExtConfirmedMembers','function ')+'; return cdayExtConfirmedMembers;')();
      const ts=fs.readFileSync(process.env.HOME+'/Projects/yugym-booking-system-app/supabase/functions/line-closeday/index.ts','utf8');
      const blk=ts.slice(ts.indexOf('// <ext-confirm>'), ts.indexOf('// </ext-confirm>'))
        .replace(/\): Set<string> \{/,') {').replace(/: (any\[\]|Set<string>|any|string)(?=[,)\s=;])/g,'');
      const beFn=new Function(blk+'; return extConfirmedMembers;')();
      const B=[
        {id:'b1',member_id:'mA',ticket_id:'tA'},                                  // 單人課，有延
        {id:'b2',member_id:'mB',ticket_id:'tB'},                                  // 單人課，沒延
        {id:'b3',member_ids:['mC','mD','mE','mE'],seat_tickets:{mC:'tC',mE:'tE1','mE#2':'tE2'}},  // 團課：mD 自己報名沒記票；mE 兩格
        {id:'b4',member_id:'mC',ticket_id:'tC2'},                                 // mC 另一堂沒延
        {id:'b5',member_ids:['mF','mF'],seat_tickets:{mF:'tF'}},                  // mF 兩格只記一格
      ];
      const done=new Set(['tA','tC','tE1','tE2','tF']);
      const want=['mA','mE'];
      eq('★★★ App：只有每一堂、每一格的票都確認延了的會員才寫延長', [...feFn(B,done)].sort(), want);
      eq('★★★ LINE：同一份判斷，結果一樣', [...beFn(B,done)].sort(), want);
      eq('★★★ 展延整個失敗（沒有確認到任何一張）→ 沒有人寫延長', [...feFn(B,new Set())], []);

      /* 實跑 _cdayRun：一堂取消沒成功、展延部分成功 / 整個失敗 */
      const runCday=async(rpcImpl)=>{
        const bk={
          k1:{id:'k1',date:'2027-04-01',status:'booked',member_id:'m1',ticket_id:'t1'},
          k2:{id:'k2',date:'2027-04-01',status:'booked',member_id:'m2',ticket_id:'t2'},
          k3:{id:'k3',date:'2027-04-01',status:'booked',member_id:'m3',ticket_id:'t3'},   // 這堂取消會失敗
        };
        const notes=[], invokes=[], rpcs=[], toasts=[];
        const env={
          isManagerUp:()=>true, window:{_cdayGo:{ds:'2027-04-01',doExt:true,days:7,doNotify:true,why:'typhoon'}},
          cdayReasonText:()=>'臨時停課・颱風停課', cdayReasonOf:()=>({line:'因颱風停課'}),
          cdayStat:async()=>({bs:Object.values(bk).map(x=>Object.assign({},x)), tk:[{id:'t1'},{id:'t2'},{id:'t3'}], n:3}),
          document:{getElementById:()=>null},
          dbGet:async(st,id)=>Object.assign({},bk[id]), dbPut:async(st,o)=>{ bk[o.id]=Object.assign({},bk[o.id],{cancel_reason:o.cancel_reason}); },
          cancelBooking:async(id)=>{ if(id!=='k3') bk[id].status='cancelled'; },        // k3：沒丟錯，但其實沒停掉
          clxRpc:async(fn,args)=>{ rpcs.push([fn,args]); return rpcImpl(args); },
          dbGetAll:async()=>[], pushNotification:async(to,type,title,body)=>notes.push([to,body]),
          sb:{functions:{invoke:async(n,o)=>{ invokes.push(o.body); return {data:{ok:true,sent:0}}; }}},
          dbCacheClear:()=>{}, closeModal:()=>{}, navTo:()=>{}, CUR_PAGE:'calendar', showToast:t=>toasts.push(t), console:{error:()=>{}},
        };
        const code=[fnSrc('cdayTickets','function '),fnSrc('cdayExtConfirmedMembers','function '),fnSrc('_cdayRun','async function ')].join('\n');
        await new Function(...Object.keys(env), code+'; return _cdayRun();')(...Object.values(env));
        return {notes,invokes,rpcs,toasts};
      };
      let r=await runCday(()=>({extended:1,skipped:0,failed:1,rejected:0,marked:['t1']}));
      eq('★★★ 取消沒成功的那堂：它的票不送去展延', r.rpcs[0][1].p_ticket_ids, ['t1','t2']);
      eq('★★★ App 通知只發給確認停掉的課的會員', r.notes.map(x=>x[0]).sort(), ['m1','m2']);
      ok('★★★ 展延確認到的那位才寫「票券效期已延長」', /票券效期已延長 7 天/.test(r.notes.find(x=>x[0]==='m1')[1]));
      ok('★★★ 展延沒成功的那位：只通知停課，不寫延長', !/延長/.test(r.notes.find(x=>x[0]==='m2')[1]) && /課程已取消/.test(r.notes.find(x=>x[0]==='m2')[1]));
      ok('★★ 畫面講清楚：2 堂停掉、1 堂沒停成、1 位通知只寫停課',
         /已停課 2 堂（1 堂沒停成/.test(r.toasts[0]) && /其中 1 位沒確認到展延，通知只寫停課/.test(r.toasts[0]), r.toasts[0]);
      r=await runCday(()=>{ throw new TypeError('Failed to fetch'); });
      ok('★★★ 展延整個失敗：所有 App 通知都不寫延長', r.notes.length===2 && r.notes.every(x=>!/延長/.test(x[1])), r.notes);
      const lc=fs.readFileSync(process.env.HOME+'/Projects/yugym-booking-system-app/supabase/functions/line-closeday/index.ts','utf8');
      ok('★★★ LINE：逐位判斷要不要寫延長（讀那天的展延紀錄，讀不到就都不寫）',
         /const withExt = extDays > 0 && extOk\.has\(mid\);/.test(lc) && /text: textOf\(withExt\)/.test(lc)
         && /from\('closure_day_marks'\)[\s\S]*?if \(!mkErr\) extOk = extConfirmedMembers/.test(lc)
         && !/concat\(extDays > 0 \? \[`票券效期已延長/.test(lc));
      ok('★★ LINE 名單仍只取那天確認停掉的課（cancelled＋臨時停課／天災停課開頭）',
         /\.eq\('date', date\)\.eq\('status', 'cancelled'\)\s*\.or\('cancel_reason\.like\.臨時停課\*,cancel_reason\.like\.天災停課\*'\)/.test(lc));
    }
  })().then(()=>{
    console.log(`\n${fail?'✗':'✓'} ${pass} 通過 / ${fail} 失敗`);
    process.exit(fail?1:0);
  });
}
