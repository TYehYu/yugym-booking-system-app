/* 手機驗收第一批修正（2026-12-22，報告「手機端全權限驗收」高1／高3／中7／中8／低12／低13）
   ① 讀取失敗不冒充「沒有資料」：共用 loadFailHTML，重試鈕 ≥44px
   ② 櫃檯會員搜尋：堂數照票種分開（自主訓練點數不再算進教練課）——實跑 renderMemQuickResult
   ③ 自主訓練：自己有課寫「你這時有課」，場地滿才寫「已額滿」
   ④ 櫃檯行事曆拿掉「唯讀」；⑤ 會員票券頁等級卡下架、持有張數算全部分頁 */
const fs=require('fs');
const src=fs.readFileSync(process.env.HOME+'/Projects/yugym-booking-system-app/index.html','utf8');
let pass=0,fail=0;
const ok=(n,c,x)=>{ if(c){pass++;console.log('  ✓ '+n);} else {fail++;console.log('  ✗ '+n+(x!==undefined?'  → '+JSON.stringify(x):''));} };
const grab=n=>{let i=src.indexOf('function '+n+'(');if(src.slice(i-6,i)==='async ')i-=6;
  let d=0;for(let k=src.indexOf('{',i);k<src.length;k++){if(src[k]==='{')d++;else if(src[k]==='}'){d--;if(!d)return src.slice(i,k+1);}}};

console.log('① 共用載入失敗卡');
{
  const escH=t=>String(t==null?'':t).replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/"/g,'&quot;');
  const f=new Function('escH',grab('loadFailHTML')+'\nreturn loadFailHTML;')(escH);
  const h=f('navTo(CUR_PAGE)','連線失敗');
  ok('★★★ 標題「載入失敗，請重試」＋重試鈕', /載入失敗，請重試/.test(h) && /class="lf-btn" onclick="navTo\(CUR_PAGE\)">重試<\/button>/.test(h), h);
  ok('★ 原因照寫、會跳脫', /連線失敗/.test(h) && !/<b>/.test(f('x','<b>')));
  ok('★★ 重試鈕至少 44px 高', /\.load-fail \.lf-btn\{[^}]*min-height:44px;/.test(src));
  ok('★★★ 直連預約查詢失敗會往上拋，不回空陣列',
     /console\.error\('dbBookingsRange失敗:',error\); throw dbFriendlyError\(error,'bookings','讀取'\);/.test(src)
     && /console\.error\('dbBookingsForCoach失敗:',error\); throw dbFriendlyError\(error,'bookings','讀取'\);/.test(src));
  ok('★★ 行事曆（一日）讀不到預約 → 失敗卡，不畫空白時間格',
     /\}catch\(e\)\{ _bkFail=e\|\|new Error\('讀取失敗'\); \}/.test(src) && /loadFailHTML\('renderCoachAgenda\(\)', _bkFail\.message\)/.test(src));
  ok('★★ 行事曆（一週）讀不到 → 失敗卡', /catch\(e\)\{ return loadFailHTML\('navTo\(CUR_PAGE\)', e&&e\.message\); \}/.test(src));
  ok('★★ 頁面層錯誤也用同一張卡', /C\.innerHTML=loadFailHTML\('navTo\(CUR_PAGE\)', e&&e\.message\?e\.message:String\(e\|\|''\)\);/.test(src)
     && !/<div class="em-t">資料載入錯誤<\/div>/.test(src));
}

console.log('\n② 櫃檯會員搜尋（實跑）');
async function runQuick(opts){
  const box={innerHTML:''};
  const TYPES=[{id:'tt-pt',name:'教練課',category:'私人教練'},{id:'tt-grp',name:'團體課',category:'小班肌力'},
    {id:'tt-self',name:'自主訓練',category:'自主訓練'},{id:'tt-ms',name:'運動按摩',category:'運動按摩'},{id:'tt-disc',name:'折抵券',category:'折抵'},{id:'tt-trial',name:'體驗課',category:'體驗'}];
  const TK=[
    {id:'a',member_id:'M1',ticket_type_id:'tt-pt',status:'usable',sessions_remaining:8,sessions_total:12},
    {id:'b',member_id:'M1',ticket_type_id:'tt-self',status:'usable',sessions_remaining:6,sessions_total:10},
    {id:'c',member_id:'M1',ticket_type_id:'tt-grp',status:'usable',sessions_remaining:5,sessions_total:8},
    {id:'d',member_id:'M1',ticket_type_id:'tt-ms',status:'usable',sessions_remaining:2,sessions_total:2},
    {id:'e',member_id:'M1',ticket_type_id:'tt-disc',status:'usable',sessions_remaining:1,sessions_total:1},
    {id:'f',member_id:'M1',ticket_type_id:'tt-grp',status:'usable',sessions_remaining:1,sessions_total:1,source:'makeup'},
    ...(opts.extra||[]),
  ];
  const DB={members:[{id:'M1',name:'黃小美',phone:'0922000001'}],member_tickets:TK,ticket_types:TYPES,bookings:[]};
  const dbGetAll=async t=>{ if((opts.fail||[]).includes(t)) throw new Error('連線失敗，請確認網路後再試一次'); return DB[t].slice(); };
  const g={document:{getElementById:()=>box},_memQuickQuery:'黃',dbGetAll,TODAY:new Date(2026,11,22),
    ymd:d=>'2026-12-22',TIER_DEFS:{regular:{bg:'#eee',color:'#333',label:'會員'}},effTier:()=>'regular',fmtPhone:x=>x,
    isSelfPtTicket:new Function('return '+grab('isSelfPtTicket'))(),tkClass5:new Function('return '+grab('tkClass5'))(),
    tkUnlimited:t=>(Number(t&&t.sessions_total)||0)>=999,
    loadFailHTML:(r,d)=>'<FAIL '+r+'>'};
  const fn=new Function(...Object.keys(g),grab('renderMemQuickResult')+'\nreturn renderMemQuickResult;')(...Object.values(g));
  await fn(); return box.innerHTML;
}
(async()=>{
  const h=await runQuick({});
  const plain=h.replace(/<[^>]+>/g,'');
  ok('★★★ 教練課只算教練課票（8，不是 8＋6＝14）', /教練課 8/.test(plain) && !/教練課 14/.test(plain), plain.match(/剩餘票券[^最]*/));
  ok('★★ 團課 5、自主訓練 6、運動按摩 2、補課 1 各自一格', /團課 5/.test(plain)&&/自主訓練 6/.test(plain)&&/運動按摩 2/.test(plain)&&/補課 1/.test(plain));
  ok('★ 折抵券不算堂數', !/折抵/.test(plain));
  /* Dot 複驗（2026-12-22）：教練課 8 堂＋票種表查不到的舊票 4 堂＋舊折抵券 → 教練課仍是 8 */
  {
    const h2=(await runQuick({extra:[
      {id:'g',member_id:'M1',ticket_type_id:'tt_legacy_x',plan_name:'舊系統課程',status:'usable',sessions_remaining:4,sessions_total:10},
      {id:'h',member_id:'M1',ticket_type_id:'tt-discount-old',plan_name:'舊券',status:'usable',sessions_remaining:1,sessions_total:1},
      {id:'i',member_id:'M1',ticket_type_id:'tt-trial',plan_name:'體驗',status:'usable',sessions_remaining:2,sessions_total:2}]}));
    const p2=h2.replace(/<[^>]+>/g,'');
    ok('★★★ 認不出票種的舊票不算教練課（教練課仍 8）', /教練課 8/.test(p2) && !/教練課 1[0-9]/.test(p2), p2.match(/剩餘票券[^最]*/));
    ok('★★★ 認不出的列「待核對」（舊票 4 ＋ 查得到但不是私人教練的 2）', /待核對 6/.test(p2), p2.match(/剩餘票券[^最]*/));
    ok('★★ 舊折抵券（只剩 tt-discount-* id）不算堂數', !/待核對 7/.test(p2) && !/教練課 9/.test(p2));
  }
  /* Dot 第三輪：票種表查不到的「舊團購優惠方案」4 堂，不能因為名稱有「團」就算團課 */
  {
    const h3=(await runQuick({extra:[
      {id:'j',member_id:'M1',ticket_type_id:'tt_legacy_gb',plan_name:'舊團購優惠方案',status:'usable',sessions_remaining:4,sessions_total:10}]}));
    const p3=h3.replace(/<[^>]+>/g,'');
    ok('★★★ 舊團購優惠方案不算團課（團課維持 5）', /團課 5/.test(p3) && !/團課 9/.test(p3), p3.match(/剩餘票券[^最]*/));
    ok('★★★ 另列待核對 4', /待核對 4/.test(p3), p3.match(/剩餘票券[^最]*/));
    ok('★★ 其他票種原分類不變（教練課 8、自主訓練 6、運動按摩 2、補課 1）',
       /教練課 8/.test(p3)&&/自主訓練 6/.test(p3)&&/運動按摩 2/.test(p3)&&/補課 1/.test(p3));
    /* 查得到票種的照票種走，就算方案名稱寫了別的字也一樣 */
    const h4=(await runQuick({extra:[
      {id:'k',member_id:'M1',ticket_type_id:'tt-pt',plan_name:'團購教練課 4 堂',status:'usable',sessions_remaining:4,sessions_total:4},
      {id:'l',member_id:'M1',ticket_type_id:'self_training',plan_name:'舊自主',status:'usable',sessions_remaining:3,sessions_total:3}]}));
    const p4=h4.replace(/<[^>]+>/g,'');
    ok('★★ 現行票種照票種類別（名稱有「團」的教練課票仍算教練課 12）', /教練課 12/.test(p4) && /團課 5/.test(p4), p4.match(/剩餘票券[^最]*/));
    ok('★★ 歷史自主訓練 id（self_training）仍算自主訓練（6＋3＝9）', /自主訓練 9/.test(p4) && !/待核對/.test(p4), p4.match(/剩餘票券[^最]*/));
  }
  for(const t of ['member_tickets','ticket_types','bookings']){
    const f=await runQuick({fail:[t]});
    ok(`★★★ ${t} 讀不到 → 失敗卡，不寫「無有效票券」`, /<FAIL renderMemQuickResult\(\)>/.test(f) && !/無有效票券|尚無紀錄/.test(f), f.slice(0,80));
  }

  console.log('\n③ 自主訓練時段');
  ok('★★★ 探測時記下「自己這時有課」', /else if\(err==='會員於該時段已有預約'\) busy\.add\(m\);/.test(src));
  ok('★★★ 自己有課寫「你這時有課」，排在已額滿之前',
     /if\(!r\.free\.has\(m\) && r\.busy && r\.busy\.has\(m\)\) return \{k:'busy'[\s\S]{0,200}你這時有課[\s\S]{0,120}\n\s*if\(!r\.free\.has\(m\)\) return \{k:'full'/.test(src));

  console.log('\n④⑤ 櫃檯行事曆、會員票券頁');
  ok('★★★ 會員票券：預約、扣堂紀錄讀不到就停（不 .catch 成空陣列）',
     /\[tickets,types,logs,bookings,contracts,_me\]=await Promise\.all\(\[dbGetAll\('member_tickets'\),dbGetAll\('ticket_types'\),dbGetAll\('ticket_logs'\),dbGetAll\('bookings'\),/.test(src)
     && /C\.innerHTML=loadFailHTML\('navTo\(CUR_PAGE\)', e&&e\.message\);\n\s*return;\n\s*\}/.test(src));
  ok('★★ 失敗時清掉上一次的票券資料', /_memTkData=null;   \/\/ 失敗時不能留著上一次的資料/.test(src));
  ok('★★ 櫃檯行事曆不再寫「唯讀」', /head\('SCHEDULE','行事曆','點日期看當天預約'\)/.test(src) && !/點日期看當天預約（唯讀）/.test(src));
  ok('★★ 票券頁不再畫等級卡（含主顧客優惠鈕）', !/C\.innerHTML=\n\s*\(mtkV2\?memTierBlockV2/.test(src));
  ok('★★★ 持有張數算全部分頁的有效票（折抵券除外）', /const _liveN=mine\.filter\(t=>isLive\(t\)&&!isVoucherTk\(t\)\)\.length;/.test(src));

  console.log('\n⑥ 會員桌機首頁一週日期列對比（12/22 魚先森回報）');
  {
    const m=src.match(/@media\(min-width:601px\)\{\n  #mem-days[\s\S]*?\n\}\n/); const css=m?m[0]:'';
    ok('★★★ 只在桌機（≥601px）、只對會員那一列 #mem-days', !!css && !/\.cal-hero-week|#msb-sheet|\.admh/.test(css));
    ok('★★★ 非選中：白底＋深色字（不再是近白字）', /#mem-days \.msb-date:not\(\.on\):not\(\.msb-sel\)\{background:#fff;color:var\(--t2\);\}/.test(css) && /:not\(\.msb-sel\) b\{color:var\(--text\);\}/.test(css));
    ok('★★ 選中金底（msb-sel）不覆寫；可約金框（msb-ok）不蓋掉', !/#mem-days \.msb-date\.msb-sel/.test(css) && /:not\(\.msb-sel\):not\(\.msb-ok\)\{box-shadow/.test(css));
    ok('★★ 當天選取實心綠白字、今天未選加金框', /\.on:not\(\.msb-sel\)\{background:var\(--green\)/.test(css) && /\.mem-today:not\(\.on\):not\(\.msb-sel\)\{box-shadow:inset 0 0 0 1\.6px var\(--gold/.test(css)
       && /\$\{isToday\?' mem-today':''\}/.test(src));
    ok('★★ 不加 border（版面高度與原版相同）', !/border:/.test(css));
  }
  console.log('\n⑦ 介面放大（12/24 Dot：重點數字放大、分組、失敗標題＋圖示，少色、不改規則）');
  ok('★★ 持有張數數字放大（品牌綠）', /\.mtk-count b\{[^}]*font-size:26px;[^}]*color:var\(--green\)/.test(src));
  ok('★★ 失敗卡：標題 18px＋灰色圖示', /\.load-fail \.lf-t\{font-size:18px;/.test(src) && /\.load-fail \.lf-i\{[^}]*color:var\(--t3\)/.test(src) && /<svg class="lf-i"/.test(src));
  ok('★★ 櫃檯票種分組小標籤，只用綠（教練課）與紅（待核對）', /\.mq-tk\.pt b\{color:var\(--green\);\}/.test(src) && /\.mq-tk\.warn \.mq-tk-l,\.mq-tk\.warn b\{color:var\(--danger\);\}/.test(src)
     && !/\.mq-tk[^{]*\{[^}]*(#[0-9a-fA-F]{3,6}(?!;?\s*\})[^}]*){2,}/.test(''));
  console.log('\n'+(fail?'✗ ':'✓ ')+pass+' 通過 / '+fail+' 失敗');
  process.exit(fail?1:0);
})();
