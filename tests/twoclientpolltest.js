/* 兩台電腦的輪詢實測模擬（2026-12-19 PR #1 第一輪審查）
   問題：A 電腦預約／簽到／收款之後，B 電腦不用手動重新整理，能不能在原本的輪詢時間內看到？
   新做法（先問 fn_change_tick）跟舊做法（每輪都打 fn_table_sigs／fn_change_sig）是否同一輪就看到？

   做法：
   ・A、B 兩個「瀏覽器」各自一份真程式碼（changeTick／tableSigs／remoteSigChanged／dbCacheClear
     一律由 index.html 逐字抽出），各有自己的快取狀態，只共用同一份假資料庫。
   ・假資料庫照正式庫的 SQL 定義寫：每張表的寫入都由觸發器寫進 change_log（seq 只增不減）；
     fn_change_tick＝change_log 的「筆數:seq 總和」；fn_table_sigs＝每張表「筆數:整列雜湊和」；
     fn_change_sig 逐項照 hr08_priv.fn_change_sig 的公式。
   ・時間用假時鐘，B 照正式的間隔輪詢：行事曆每 10 秒（startCalPoll）、首頁每 12 秒（_dashPollTimer），
     輪詢內容照抄那兩支 setInterval 的流程。
   執行：node tests/twoclientpolltest.js（在 repo 根目錄） */
const fs=require('fs'), path=require('path');
const src=fs.readFileSync(path.join(__dirname,'..','index.html'),'utf8');
const grabFn=n=>{let i=src.indexOf('function '+n+'(');if(i<0)return'';if(src.slice(i-6,i)==='async ')i-=6;
  let d=0;for(let k=src.indexOf('{',i);k<src.length;k++){if(src[k]==='{')d++;else if(src[k]==='}'){d--;if(!d)return src.slice(i,k+1);}}return'';};
let pass=0, fail=0;
const ok=(name,cond,extra)=>{ if(cond){pass++;console.log('  ✓ '+name);} else {fail++;console.log('  ✗ '+name+(extra!==undefined?'  → '+JSON.stringify(extra):''));} };

/* ── 假時鐘 ── */
const clock={now:0};
const FakeDate={now:()=>clock.now};

/* ── 共用的假資料庫（照正式庫 SQL 定義）── */
function hashtext(s){ let h=0; for(let i=0;i<s.length;i++){ h=(Math.imul(h,31)+s.charCodeAt(i))|0; } return h; }
function makeDB(){
  const T={bookings:[],member_tickets:[],purchases:[],attendance:[],shifts:[],member_link_requests:[],ticket_logs:[],members:[]};
  const log=[]; let seq=1000;
  const db={T, log, noTick:false, heavy:0,
    // 觸發器：AFTER INSERT OR UPDATE OR DELETE FOR EACH ROW → change_log
    write(tbl,op,row){
      const a=T[tbl];
      if(op==='I') a.push(Object.assign({},row));
      else if(op==='U'){ const r=a.find(x=>x.id===row.id); Object.assign(r,row); }
      else if(op==='D'){ const i=a.findIndex(x=>x.id===row.id); a.splice(i,1); }
      log.push({seq:++seq, tbl, row_id:row.id, op, at:clock.now});
    },
    prune(beforeAt){ for(let i=log.length-1;i>=0;i--) if(log[i].at<beforeAt) log.splice(i,1); },
    fn_change_tick(){ return log.length+':'+log.reduce((s,r)=>s+r.seq,0); },
    fn_table_sigs(){ db.heavy++; const o={};
      for(const k of Object.keys(T)) o[k]=T[k].length+':'+T[k].reduce((s,r)=>s+hashtext(JSON.stringify(r)),0);
      o._log=log.length?String(Math.max(...log.map(r=>r.at))):''; return o; },
    fn_change_sig(){ db.heavy++;
      const b=T.bookings, mx=b.reduce((m,r)=>Math.max(m,r.checked_in_at||0,r.cancelled_at||0,r.created_at||0),0);
      return [b.length, b.reduce((s,r)=>s+(r.duration||0),0), b.reduce((s,r)=>s+(Array.isArray(r.member_ids)?r.member_ids.length:0),0),
        b.filter(r=>r.status==='checked_in').length, b.filter(r=>r.status==='cancelled').length, b.length?String(mx):'',
        T.member_tickets.length, T.member_tickets.reduce((s,r)=>s+(r.sessions_remaining||0),0),
        T.member_link_requests.length, T.member_link_requests.filter(r=>r.status==='pending').length,
        T.purchases.length,
        T.attendance.length, T.attendance.reduce((s,r)=>s+((r.clock_in||'')+(r.clock_out||'')).length,0),
        T.shifts.length, T.shifts.reduce((s,r)=>s+(r.hours||0),0)].join('|'); }
  };
  return db;
}

/* ── 一台電腦＝一份真程式碼＋自己的狀態 ── */
function makeClient(db,name){
  const calls=[]; let hook=null;
  const sb={rpc:async(n)=>{ calls.push(n);
    let res;
    if(n==='fn_change_tick') res=db.noTick?{data:null,error:{code:'PGRST202'}}:{data:db.fn_change_tick(),error:null};
    else if(n==='fn_table_sigs') res={data:db.fn_table_sigs(),error:null};
    else if(n==='fn_change_sig') res={data:db.fn_change_sig(),error:null};
    if(hook && await hook(n)) hook=null;   // 模擬「回應在路上時，另一台電腦寫入」（觸發一次就拿掉）
    return res; }};
  const window={_dbStat:[],_remoteSig:null};
  const code=['let _sigPromise=null,_sigAt=0,_tickPromise=null,_tickAt=0,_tickOff=false,_sigsCache=null,_sigsTick=null,_rsTick=null;',
    "let _sigWarned='';", 'const _dbCache=new Map(); const tbl=s=>s; function tkCntMemoClear(){} function occCacheClear(){}',
    grabFn('changeTick'), grabFn('tableSigs'), grabFn('remoteSigChanged'), grabFn('dbCacheClear')].join('\n');
  const api=new Function('sb','window','console','Date', code+'\nreturn {tableSigs,remoteSigChanged,dbCacheClear};')(sb,window,{warn(){}},FakeDate);
  const c={name, api, calls, window, sigs:null, setHook(h){hook=h;}};
  /* 行事曆輪詢（startCalPoll 的 setInterval 內容）：簽章沒變就跳過；變了 → dbCacheClear ＋ dbGetAll（先拿表簽章） */
  c.calPoll=async()=>{
    if(!(await api.remoteSigChanged())) return [];
    api.dbCacheClear(['bookings','member_tickets']);
    const s=await api.tableSigs();
    const changed=s&&c.sigs?Object.keys(s).filter(k=>k!=='_log'&&s[k]!==c.sigs[k]):[];
    if(s) c.sigs=s;
    return changed;
  };
  /* 首頁輪詢（_dashPollTimer 的 setInterval 內容）：簽章變了才重抓 */
  c.dashPoll=async()=>api.remoteSigChanged();
  /* 開頁面：記下基準 */
  c.open=async()=>{ await api.remoteSigChanged(); c.sigs=await api.tableSigs(); };
  return c;
}
/* A 電腦的操作：寫入後照真程式的規矩 dbCacheClear（自己的寫入立刻失效） */
const OPS={
  預約(db,A){ db.write('bookings','I',{id:'bk_new',status:'booked',duration:60,member_ids:['m1'],created_at:clock.now});
             db.write('member_tickets','U',{id:'mt1',sessions_remaining:9});
             db.write('ticket_logs','I',{id:'tl_new',kind:'deduct'}); A.api.dbCacheClear(['bookings','member_tickets','ticket_logs']); },
  簽到(db,A){ db.write('bookings','U',{id:'bk_new',status:'checked_in',checked_in_at:clock.now}); A.api.dbCacheClear(['bookings']); },
  收款(db,A){ db.write('purchases','I',{id:'pu_new',amount:3000}); A.api.dbCacheClear(['purchases']); },
};
function seed(db){
  db.write('bookings','I',{id:'bk0',status:'booked',duration:60,member_ids:['m0'],created_at:-1});
  db.write('member_tickets','I',{id:'mt1',sessions_remaining:10});
  db.write('purchases','I',{id:'pu0',amount:1000});
}

/* 跑一條時間線：A 在 events 的時間點操作，B 照 interval 輪詢，記下 B 每個操作在幾秒後看到 */
async function runTimeline({noTick, interval, kind, events, until}){
  clock.now=0; const db=makeDB(); seed(db); db.noTick=!!noTick;
  const A=makeClient(db,'A'), B=makeClient(db,'B');
  await A.open(); await B.open(); db.heavy=0;
  const seen={}; let ei=0;
  for(let t=interval; t<=until; t+=interval){
    while(ei<events.length && events[ei].at<=t){ clock.now=events[ei].at; OPS[events[ei].op](db,A); ei++; }
    clock.now=t;
    const r = kind==='cal' ? await B.calPoll() : await B.dashPoll();
    const hit = kind==='cal' ? r.length>0 : r;
    if(hit) for(const e of events) if(e.at<=t && seen[e.op]===undefined) seen[e.op]={at:t, delay:+(t-e.at).toFixed(1), tables:kind==='cal'?r:null};
  }
  return {seen, heavy:db.heavy, B, db};
}

(async()=>{
const EV=[{op:'預約',at:13400},{op:'簽到',at:41700},{op:'收款',at:77200}];

console.log('① 行事曆（B 每 10 秒輪詢）：A 預約、簽到、收款');
const calNew=await runTimeline({interval:10000, kind:'cal', events:EV, until:120000});
const calOld=await runTimeline({noTick:true, interval:10000, kind:'cal', events:EV, until:120000});
for(const e of EV){
  const n=calNew.seen[e.op], o=calOld.seen[e.op];
  ok(`★ ${e.op}（A 在第 ${e.at/1000} 秒）：B 在第 ${n&&n.at/1000} 秒看到，延遲 ${n&&n.delay/1000} 秒 ≤ 10 秒`, n && n.delay<=10000, n);
  ok(`　　跟舊做法同一輪看到（舊做法第 ${o&&o.at/1000} 秒）`, n && o && n.at===o.at, {n,o});
}
ok('　　B 看到的是對的表：預約→bookings、member_tickets', calNew.seen['預約'] && ['bookings','member_tickets'].every(t=>calNew.seen['預約'].tables.includes(t)), calNew.seen['預約']);
ok('　　簽到→bookings', calNew.seen['簽到'] && calNew.seen['簽到'].tables.includes('bookings'), calNew.seen['簽到']);
ok('　　收款→purchases', calNew.seen['收款'] && calNew.seen['收款'].tables.includes('purchases'), calNew.seen['收款']);
ok(`★ 同樣 12 輪，重的簽章 RPC：新做法 ${calNew.heavy} 次、舊做法 ${calOld.heavy} 次`, calNew.heavy<calOld.heavy, {new:calNew.heavy, old:calOld.heavy});

console.log('② 首頁（B 每 12 秒輪詢）：A 預約、簽到、收款');
const dNew=await runTimeline({interval:12000, kind:'dash', events:EV, until:120000});
const dOld=await runTimeline({noTick:true, interval:12000, kind:'dash', events:EV, until:120000});
for(const e of EV){
  const n=dNew.seen[e.op], o=dOld.seen[e.op];
  ok(`★ ${e.op}：B 在第 ${n&&n.at/1000} 秒看到，延遲 ${n&&n.delay/1000} 秒 ≤ 12 秒，跟舊做法同一輪`, n && n.delay<=12000 && o && n.at===o.at, {n,o});
}
ok(`　　重的簽章 RPC：新做法 ${dNew.heavy} 次、舊做法 ${dOld.heavy} 次`, dNew.heavy<dOld.heavy, {new:dNew.heavy, old:dOld.heavy});

console.log('③ 都沒人動：B 不再打重的簽章 RPC，也不會誤判有變');
{ clock.now=0; const db=makeDB(); seed(db); const B=makeClient(db,'B'); await B.open(); db.heavy=0;
  let any=false; for(let t=10000;t<=300000;t+=10000){ clock.now=t; if((await B.calPoll()).length) any=true; }
  ok('★ 30 輪都沒有誤判', !any);
  ok('★ 30 輪 fn_table_sigs／fn_change_sig 都是 0 次（只問 fn_change_tick）', db.heavy===0, db.heavy);
}

console.log('④ 競速：B 剛拿到 tick、還沒拿到簽章時，A 寫入');
{ clock.now=0; const db=makeDB(); seed(db); const A=makeClient(db,'A'), B=makeClient(db,'B'); await A.open(); await B.open();
  clock.now=10000;
  B.setHook(async n=>{ if(n==='fn_change_tick'){ OPS['預約'](db,A); return true; } });   // tick 回應在路上時 A 預約
  const r1=await B.calPoll();
  clock.now=20000; const r2=r1.length?[]:await B.calPoll();
  ok('★ 最晚下一輪（10 秒內）就看到，不會漏', r1.length>0 || r2.includes('bookings'), {r1,r2});
  clock.now=30000; const r3=await B.calPoll();
  ok('　　看到之後不會一直誤判有變', r3.length===0, r3);
}
{ clock.now=0; const db=makeDB(); seed(db); const A=makeClient(db,'A'), B=makeClient(db,'B'); await A.open(); await B.open();
  clock.now=5000; OPS['預約'](db,A);                           // 先有一筆異動，B 這一輪才會真的去算變更簽章
  clock.now=12000;
  B.setHook(async n=>{ if(n==='fn_change_sig'){ OPS['收款'](db,A); return true; } });   // 變更簽章回應在路上時 A 收款
  const r1=await B.dashPoll();
  clock.now=24000; const r2=await B.dashPoll();
  ok('★ 首頁也一樣：這一輪看到預約；簽章回應在路上時的收款，下一輪（12 秒內）看到', r1===true && r2===true, {r1,r2});
  clock.now=36000; const r3=await B.dashPoll();
  ok('　　之後不會一直誤判有變', r3===false, r3);
}

console.log('⑤ 2 秒共用視窗內寫入：不會被舊的 tick 擋住');
{ clock.now=0; const db=makeDB(); seed(db); const A=makeClient(db,'A'), B=makeClient(db,'B'); await A.open(); await B.open();
  clock.now=10000; await B.calPoll();                        // B 在 10.0 秒問過 tick
  clock.now=10500; db.write('bookings','U',{id:'bk0',status:'checked_in',checked_in_at:clock.now}); A.api.dbCacheClear(['bookings']);   // A 在 10.5 秒簽到（還在 B 的 2 秒共用視窗內）
  clock.now=11000; const sideRead=await B.api.tableSigs();    // B 同一頁另一個讀取，沿用了 10.0 秒的 tick
  clock.now=20000; const r=await B.calPoll();
  ok('★ 下一輪輪詢就看到 bookings 變了', r.includes('bookings'), r);
}

console.log('⑥ 每小時清理 change_log（資料沒變，但 tick 會變）');
{ clock.now=0; const db=makeDB(); seed(db); const B=makeClient(db,'B'); await B.open();
  clock.now=10000; await B.calPoll(); db.heavy=0;
  db.prune(1);   // 刪掉舊紀錄
  clock.now=20000; const r=await B.calPoll();
  ok('★ 不會誤判有變（不重繪）', r.length===0, r);
  ok('　　只多算一次簽章（安全的方向）', db.heavy>=1 && db.heavy<=2, db.heavy);
  clock.now=30000; db.heavy=0; await B.calPoll();
  ok('　　下一輪又回到只問 tick', db.heavy===0, db.heavy);
}

console.log('⑦ A 自己的畫面：寫入後馬上看得到，不用等輪詢');
{ clock.now=0; const db=makeDB(); seed(db); const A=makeClient(db,'A'); await A.open();
  const before=A.sigs.bookings;
  clock.now=500; OPS['預約'](db,A);
  clock.now=600; const s=await A.api.tableSigs();
  ok('★ 0.1 秒後 A 的簽章已是新的（dbCacheClear 會丟掉 tick 快取）', s.bookings!==before, {before, now:s.bookings});
}

console.log((fail?'✗ ':'✓ ')+pass+' 通過 / '+fail+' 失敗');
process.exit(fail?1:0);
})();
