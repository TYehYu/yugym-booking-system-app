const {mk,NEWS,OLD}=require('./t2.js');let pass=0,fail=0;
const ok=(n,c,x)=>{c?pass++:fail++;console.log((c?'  ✓ ':'  ✗ ')+n+(c?'':'  → '+String(JSON.stringify(x)).slice(0,300)));};
const sleep=ms=>new Promise(r=>setTimeout(r,ms));
const F={__fail:1};
const TD='2026-12-03';
const PUR=[{id:'p1',created_at:TD+'T10:15:00',member_id:'m1',coach_id:'c1',ticket_id:'t1',plan_name:'私教10堂',deal_amount:12000,payment_method:'cash'},{id:'p2',created_at:'2026-12-02T10:00:00',member_id:'m1',deal_amount:999,payment_method:'cash'}];
const MEM=[{id:'m1',name:'王小明'}];
const BK=[{id:'b1',date:TD,start_time:'10:00',duration:60,status:'checked_in',category:'私人教練',coach_id:'c1',member_id:'m1',ticket_id:'t1',ticket_type_id:'tt1'},
  {id:'b2',date:TD,start_time:'12:00',duration:60,status:'booked',category:'小班肌力',coach_id:'c1',member_ids:['m1']},
  {id:'b3',date:TD,start_time:'14:00',duration:60,status:'cancelled',category:'私人教練',coach_id:'c1',member_id:'m1'}];
const TK=[{id:'t1',member_id:'m1',ticket_type_id:'tt1',plan_name:'私教10堂',status:'active',sale_kind:'new',purchase_date:TD,sessions_total:10,amount_paid:12000}];
const TT=[{id:'tt1',name:'私教',category:'私人教練'}];
const CO=[{id:'c1',name:'教練A',role:'coach',status:'active'}];
const DATA={bookings:BK,purchases:PUR,member_tickets:TK,ticket_types:TT,coaches:CO,members:MEM};
const getter=(over={})=>t=>(over[t]!==undefined?over[t]:DATA[t]);
const todayPage=async(src,strict,cfg)=>{const m=mk(src,cfg);m.els['fin-body']=m.mkEl('fin-body');m.els['ana-body']=m.mkEl('ana-body');m.base._finTab='today';
  await m.ctx.finToday();await m.ctx.anaToday(strict?{strict:true}:undefined);return m;};
(async()=>{
 console.log('① 今日頁：finToday＋anaToday（F1）');
 const cfgT=over=>({tab:'today',get:getter(over)});
 let o=await todayPage(OLD,false,cfgT({})),n=await todayPage(NEWS,true,cfgT({}));
 ok('正常非零：上下兩區新舊逐字相同',o.els['fin-body'].innerHTML===n.els['fin-body'].innerHTML&&o.els['ana-body'].innerHTML===n.els['ana-body'].innerHTML&&/12,?000/.test(n.els['fin-body'].innerHTML)&&/今日課程/.test(n.els['ana-body'].innerHTML));
 o=await todayPage(OLD,false,cfgT({purchases:[],bookings:[]}));n=await todayPage(NEWS,true,cfgT({purchases:[],bookings:[]}));
 ok('真正空資料：新舊逐字相同且仍顯示 0／原空白提示',o.els['fin-body'].innerHTML===n.els['fin-body'].innerHTML&&o.els['ana-body'].innerHTML===n.els['ana-body'].innerHTML&&/今天還沒有收款/.test(n.els['fin-body'].innerHTML)&&/今日課程/.test(n.els['ana-body'].innerHTML));
 const bad=h=>/今日營收|今日課程|已完成|今日收款|筆數|今天還沒有收款/.test(h);
 for(const [nm,ov,finBad,anaBad] of [['purchases 失敗',{purchases:F},true,true],['bookings 失敗',{bookings:F},false,true],['members 失敗',{members:F},true,false]]){
   const od=await todayPage(OLD,false,cfgT(ov)),nw=await todayPage(NEWS,true,cfgT(ov));
   const fh=nw.els['fin-body'].innerHTML,ah=nw.els['ana-body'].innerHTML;
   ok(nm+'：舊版 ana 區仍畫摘要（缺陷確認：'+(nm==='members 失敗'?'ana 不依賴 members':'假零')+'）',nm==='members 失敗'||bad(od.els['ana-body'].innerHTML),od.els['ana-body'].innerHTML.slice(0,60));
   ok(nm+'：上方 finToday '+(finBad?'失敗卡、無假數字':'維持真實數字、無失敗卡'),finBad?(/資料讀取失敗/.test(fh)&&!bad(fh)):(!/資料讀取失敗/.test(fh)&&/今日收款/.test(fh)),fh.slice(0,80));
   ok(nm+'：下方 anaToday '+(anaBad?'失敗卡、無假零':'維持真實摘要、無失敗卡'),anaBad?(/資料讀取失敗/.test(ah)&&!bad(ah)):(!/資料讀取失敗/.test(ah)&&/今日課程/.test(ah)),ah.slice(0,80));
 }
 // 兩區同時失敗後重試：兩區都恢復；連點只發一輪
 let broken=true;const cfgR={tab:'today',get:t=>broken?F:DATA[t]};
 let m=mk(NEWS,cfgR);m.els['fin-body']=m.mkEl('fin-body');m.els['ana-body']=m.mkEl('ana-body');m.base._finTab='today';
 await m.ctx.finToday();await m.ctx.anaToday({strict:true});
 ok('purchases/bookings/members 全失敗：上下各一張失敗卡',/資料讀取失敗/.test(m.els['fin-body'].innerHTML)&&/資料讀取失敗/.test(m.els['ana-body'].innerHTML));
 const c0=m.calls.length,btn={disabled:false,textContent:''};m.ctx.finTodayRetry(btn);m.ctx.finTodayRetry(btn);m.ctx.finTodayRetry(btn);await sleep(20);
 ok('重試連點三次只發一輪（今日 2 表＋摘要 2 表＝4）且按鈕停用',m.calls.length-c0===4&&btn.disabled,m.calls.length-c0);
 broken=false;m.ctx.finTodayRetry({});await sleep(20);
 ok('成功重試：兩區失敗卡都清除、數字出現（不只上方恢復）',!/資料讀取失敗/.test(m.els['fin-body'].innerHTML+m.els['ana-body'].innerHTML)&&/12,?000/.test(m.els['fin-body'].innerHTML)&&/今日課程/.test(m.els['ana-body'].innerHTML));
 // 晚到
 let res;const late=new Promise(r=>res=r);
 m=mk(NEWS,{tab:'today',get:t=>t==='bookings'?late:DATA[t]});m.els['ana-body']=m.mkEl('ana-body');m.base._finTab='today';const h1=m.els['ana-body'];const pr=m.ctx.anaToday({strict:true});
 m.els['ana-body']=m.mkEl('ana-body');m.els['ana-body'].innerHTML='NEWPAGE';res(BK);await pr;
 ok('anaToday 晚到結果（host 已換）不寫舊也不寫新 host',h1.innerHTML===''&&m.els['ana-body'].innerHTML==='NEWPAGE');
 const late2=new Promise(r=>res=r);m=mk(NEWS,{tab:'today',get:t=>t==='bookings'?late2:DATA[t]});m.els['ana-body']=m.mkEl('ana-body');m.base._finTab='today';const pr2=m.ctx.anaToday({strict:true});m.base._finTab='month';res(F);await pr2;
 ok('anaToday 晚到（頁籤已切走）不寫入',m.els['ana-body'].innerHTML==='');
 // 分析頁（無 strict）行為不變
 o=mk(OLD,{tab:'today',get:getter({bookings:F})});o.els['ana-body']=o.mkEl('ana-body');await o.ctx.anaToday();
 n=mk(NEWS,{tab:'today',get:getter({bookings:F})});n.els['ana-body']=n.mkEl('ana-body');await n.ctx.anaToday();
 ok('分析頁（不帶 strict）輸出與舊版逐字相同（本包不擴到其他呼叫）',o.els['ana-body'].innerHTML===n.els['ana-body'].innerHTML&&n.els['ana-body'].innerHTML.length>0);

 console.log('② finToday 原項目回歸');
 for(const [nm,ov] of [['purchases',{purchases:F}],['members',{members:F}]]){const x=mk(NEWS,cfgT(ov));x.els['fin-body']=x.mkEl('fin-body');x.base._finTab='today';await x.ctx.finToday();
   ok('finToday '+nm+' 拒絕：失敗卡＋無假數字',/資料讀取失敗/.test(x.els['fin-body'].innerHTML)&&!bad(x.els['fin-body'].innerHTML));}

 console.log('③ finMatrix');
 const mcfg=(over,extra)=>({tab:'matrix',get:getter(over),...extra});
 const mm=async(src,cfg)=>{const x=mk(src,cfg);x.els['fin-body']=x.mkEl('fin-body');await x.ctx.finMatrix();return x;};
 o=await mm(OLD,mcfg({}));n=await mm(NEWS,mcfg({}));
 ok('月報：代表性非零向量（預約／收款／票券／教練）新舊逐字相同',o.els['fin-body'].innerHTML===n.els['fin-body'].innerHTML&&/12,?000/.test(n.els['fin-body'].innerHTML)&&/教練A/.test(n.els['fin-body'].innerHTML),n.els['fin-body'].innerHTML.length);
 const EMPTY={bookings:[],purchases:[],member_tickets:[],ticket_types:[],coaches:[],members:[]};
 o=await mm(OLD,mcfg(EMPTY));n=await mm(NEWS,mcfg(EMPTY));
 ok('月報：真正空資料新舊逐字相同',o.els['fin-body'].innerHTML===n.els['fin-body'].innerHTML&&!/資料讀取失敗/.test(n.els['fin-body'].innerHTML));
 const T=Object.keys(DATA);
 for(const t of T){const x=await mm(NEWS,mcfg({[t]:F}));const h=x.els['fin-body'].innerHTML;
   ok('月報 '+t+' 拒絕：僅失敗卡、無表格、無「整理中」',/資料讀取失敗，暫時無法顯示完整數字/.test(h)&&!/整理中|<table/.test(h)&&h.length<1200,h.length);}
 // 無快取重試
 let bd=true;m=await mm(NEWS,{tab:'matrix',get:t=>bd?F:DATA[t]});const c1=m.calls.length,b2={};m.ctx.fmRetry(b2);m.ctx.fmRetry(b2);m.ctx.fmRetry(b2);await sleep(20);
 ok('無快取：fmRetry 連點只發一輪（6 表）',m.calls.length-c1===6&&b2.disabled,m.calls.length-c1);
 bd=false;await m.ctx.finMatrix();ok('無快取：重試成功後失敗卡清除、表格出現',!/資料讀取失敗/.test(m.els['fin-body'].innerHTML)&&/12,?000/.test(m.els['fin-body'].innerHTML));
 // 晚到（月份）
 let rs;const lt=new Promise(r=>rs=r);m=mk(NEWS,{tab:'matrix',get:t=>t==='bookings'?lt:DATA[t]});const hh=m.mkEl('fin-body');m.els['fin-body']=hh;const pm=m.ctx.finMatrix();m.base.window._finMonth='2026-11';rs(BK);await pm;
 ok('月份切換後晚到結果丟棄',!/<table|資料讀取失敗/.test(hh.innerHTML)&&/整理中/.test(hh.innerHTML));

 console.log('④ 背景核對（F2 與生命週期）');
 const cache=(get)=>({tab:'matrix',peek:t=>({data:DATA[t],stale:true}),get});
 // 失敗＋警示
 m=mk(NEWS,cache(t=>t==='purchases'?F:DATA[t]));m.els['fin-body']=m.mkEl('fin-body');await m.ctx.finMatrix();await sleep(20);
 let h=m.els['fin-body'].innerHTML;
 ok('有快取＋背景失敗：保留舊數字且標「尚未確認」＋重試',/目前為快取資料，最新狀態尚未確認/.test(h)&&/12,?000/.test(h));
 await m.ctx._fmRevalidate('2026-12');await sleep(20);
 ok('再次核對不重複插入（await 後計數＝1）',(m.els['fin-body'].innerHTML.match(/id="fm-unconf"/g)||[]).length===1,(m.els['fin-body'].innerHTML.match(/id="fm-unconf"/g)||[]).length);
 // 成功且筆數相同 → 恢復
 let flip=true;m=mk(NEWS,cache(t=>(flip&&t==='purchases')?F:DATA[t]));m.els['fin-body']=m.mkEl('fin-body');await m.ctx.finMatrix();await sleep(20);
 ok('（前置）第一輪失敗已有警示',/尚未確認/.test(m.els['fin-body'].innerHTML));
 flip=false;await m.ctx._fmRevalidate('2026-12');await sleep(20);
 ok('背景成功且筆數相同：警示被清除，舊數字保留',!/尚未確認/.test(m.els['fin-body'].innerHTML)&&/12,?000/.test(m.els['fin-body'].innerHTML));
 // 有快取按重試：警示生命週期＋請求有界
 let st=true;m=mk(NEWS,cache(t=>(st&&t==='purchases')?F:DATA[t]));m.els['fin-body']=m.mkEl('fin-body');await m.ctx.finMatrix();await sleep(20);
 let cc=m.calls.length;const bt={};m.ctx.fmRetry(bt);m.ctx.fmRetry(bt);m.ctx.fmRetry(bt);await sleep(30);
 const g1=(m.els['fin-body'].innerHTML.match(/id="fm-unconf"/g)||[]).length;
 ok('有快取、仍失敗時按重試（連點三次）：警示仍只有一則，請求為一輪重繪＋一輪核對（≤12 次）',g1===1&&m.calls.length-cc<=12,[g1,m.calls.length-cc]);
 st=false;m.ctx.fmRetry({});await sleep(30);
 ok('有快取、重試成功：警示清除、舊數字保留',!/尚未確認|資料讀取失敗/.test(m.els['fin-body'].innerHTML)&&/12,?000/.test(m.els['fin-body'].innerHTML));
 // F2 晚到 host：延遲 reject 期間換成同月新 host
 let rej;const dl=new Promise((_,r)=>rej=()=>r(new Error('late fail')));
 m=mk(NEWS,cache(t=>t==='purchases'?dl:DATA[t]));const host1=m.mkEl('fin-body');m.els['fin-body']=host1;await m.ctx.finMatrix();
 const host2=m.mkEl('fin-body');host2.innerHTML='NEW SUCCESSFUL VIEW';m.els['fin-body']=host2;m.base.window._fmGen=(m.base.window._fmGen||0)+1;
 rej();await sleep(30);
 ok('F2：背景舊失敗晚到，新 host 內容逐字不變、舊 host 也不被改',host2.innerHTML==='NEW SUCCESSFUL VIEW'&&!/尚未確認/.test(host1.innerHTML),[host2.innerHTML.slice(0,60)]);
 // F2：舊核對進行中，新畫面（同月、新世代）排隊一輪，且只更新自己
 let r1;const d1=new Promise(r=>r1=r);let round=0;
 m=mk(NEWS,cache(t=>{if(t!=='purchases')return DATA[t];round++;return round===1?d1:F;}));
 const hA=m.mkEl('fin-body');m.els['fin-body']=hA;await m.ctx.finMatrix();      // 第 1 輪（hA）進行中，卡在 purchases
 const hB=m.mkEl('fin-body');m.els['fin-body']=hB;await m.ctx.finMatrix();      // 同月新畫面：第 1 輪仍忙 → 排隊
 const callsBefore=m.calls.length;r1(PUR);await sleep(40);                      // 第 1 輪成功收尾 → 輪到 hB 的核對（失敗）
 ok('F2：新畫面的必要核對被排上（第二輪失敗只標在新畫面 hB）',/尚未確認/.test(hB.innerHTML)&&!/尚未確認/.test(hA.innerHTML)&&m.calls.length>callsBefore,[/尚未確認/.test(hB.innerHTML),/尚未確認/.test(hA.innerHTML),m.calls.length-callsBefore]);
 // 其他：成功無警示、月份不符不插
 m=mk(NEWS,cache(getter()));m.els['fin-body']=m.mkEl('fin-body');await m.ctx.finMatrix();await sleep(20);
 ok('有快取＋背景成功：無警示',!/尚未確認|資料讀取失敗/.test(m.els['fin-body'].innerHTML));
 m=mk(NEWS,cache(t=>t==='members'?F:DATA[t]));m.els['fin-body']=m.mkEl('fin-body');m.base.window._fmGen=5;m.base.window._finMonth='2026-12';
 await m.ctx._fmRevalidate('2026-11');ok('月份不符不插警示',!/尚未確認/.test(m.els['fin-body'].innerHTML));

 console.log('⑤ F3 失敗卡重試鈕尺寸宣告');
 const fh=mk(NEWS,{get:()=>[]});const html=fh.ctx.finReadFailHTML('x','finTodayRetry','i');
 ok('重試鈕 min-height 使用 --ui-h（44px）且仍用標準 btn-sm',/min-height:var\(--ui-h,44px\)/.test(html)&&/btn btn-ghost btn-sm/.test(html),html);
ok('財務今日頁路由呼叫 anaToday 帶 strict（原始碼）',/else if\(_finTab==='today'\)\{ await finToday\(\); await anaToday\(\{strict:true\}\); \}/.test(NEWS));
 ok('分析頁呼叫仍為無參數 anaToday()（原始碼，不擴範圍）',/if\(_anaTab==='today'\) await anaToday\(\);/.test(NEWS));
 console.log('\n'+pass+' 通過 / '+fail+' 失敗');process.exit(fail?1:0);
})().catch(e=>{console.log('ERR',e.stack);process.exit(2)});
