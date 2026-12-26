const {chromium}=require(process.env.PW_MODULES+'/playwright-core');
const spx=require(process.env.PW_MODULES+'/@sparticuz/chromium');
const {execFileSync}=require('child_process');
const fs=require('fs');
const SUPA=fs.readFileSync(process.env.PW_MODULES+'/@supabase/supabase-js/dist/umd/supabase.js','utf8');
const OUT=process.env.OUT_DIR||'/tmp/closure-shots/';
const results=[];
const ok=(n,c,x)=>{results.push([c?'PASS':'FAIL',n,x||'']);console.log((c?'PASS ':'FAIL ')+n+(x&&!c?' → '+x:''));};
const UID={'zz-mgr':'00000000-0000-0000-0000-00000000000b','zz-fd':'00000000-0000-0000-0000-00000000000d','zz-old':'00000000-0000-0000-0000-00000000000f','zz-adm':'00000000-0000-0000-0000-00000000000a'};
const psql=(sql)=>execFileSync('psql',['-h','/tmp','-p','55432','-U','postgres','-d','closure_ui','-qAt','-c',sql],{encoding:'utf8'});
const lit=v=>v===null||v===undefined?'null':"'"+String(v).replace(/'/g,"''")+"'";
let failNext=false;
function rpc(fn,args,uid){
  const a=Object.entries(args||{}).map(([k,v])=>`${k} => ${lit(v)}`).join(', ');
  try{
    const out=psql(`select set_config('test.uid',${lit(uid)},false); select ${fn}(${a})::text;`).trim().split('\n').pop();
    if(failNext && fn==='fn_closure_confirm'){ failNext=false; return {lost:true}; }   // 寫進去了，但回應在路上掉了
    return {data:JSON.parse(out)};
  }catch(e){ const m=String(e.stderr||e.message).match(/ERROR:\s+(.*)/); return {error:{message:m?m[1]:String(e.message)}}; }
}
async function open(_b, w, h, emp, role, mgr){
  const b=await chromium.launch({executablePath:await spx.executablePath(),args:spx.args});
  const ctx0=await b.newContext({viewport:{width:w,height:h}, hasTouch:w<600, isMobile:w<600});
  const ctx={close:async()=>{ await b.close(); }};
  const p=await ctx0.newPage();
  const errs=[]; p.on('pageerror',e=>errs.push(e.message));
  await p.exposeFunction('pgRpc',(fn,args)=>rpc(fn,args,UID[emp]));
  await p.route('**/*',r=>{
    const u=r.request().url();
    if(u.startsWith('http://127.0.0.1:8765/')) return r.continue();
    if(u.includes('supabase-js')) return r.fulfill({status:200,contentType:'application/javascript',body:SUPA});
    if(/\.js(\?|$)|sdk\.js/.test(u)) return r.fulfill({status:200,contentType:'application/javascript',body:''});
    return r.abort();
  });
  await p.goto('http://127.0.0.1:8765/index.html',{waitUntil:'domcontentloaded'});
  await p.waitForTimeout(1500);
  await p.evaluate(({emp,role,mgr})=>{
    const empty={data:[],error:null,count:0};
    const chain=()=>new Proxy(function(){},{get:(t,k)=>k==='then'?(res=>Promise.resolve(empty).then(res)):chain(),apply:()=>chain()});
    sb={from:()=>chain(),
        rpc:async(fn,args)=>{ if(!/^fn_closure_/.test(fn)) return {data:null,error:{message:'offline'}};
          const r=await window.pgRpc(fn,args||{}); if(r.lost) throw new TypeError('Failed to fetch'); return r; },
        functions:{invoke:async()=>({data:null,error:null})},
        auth:{getSession:async()=>({data:{session:null}}),getUser:async()=>({data:{user:null}}),onAuthStateChange:()=>({data:{subscription:{unsubscribe(){}}}}),signOut:async()=>({})},
        channel:()=>({on(){return this},subscribe(){return this}}),removeChannel(){}};
    SESSION={role,id:emp,name:emp,is_manager:mgr,can_teach:true};
    try{ enterApp(); }catch(e){ console.log('enterApp',e.message); }
  },{emp,role,mgr});
  await p.waitForTimeout(1200);
  return {p,ctx,errs};
}
(async()=>{
  const b=null;
  /* 桌機・主管 */
  let {p,ctx,errs}=await open(b,1440,900,'zz-mgr','coach',true);
  await p.evaluate(()=>selectGroup('g_supervisor')); await p.waitForTimeout(800);
  const subs=await p.$$eval('.subnav-item',els=>els.map(e=>e.textContent.trim()));
  ok('桌機主管：班表次選單有店休與展延', subs.includes('店休與展延'), JSON.stringify(subs));
  await p.click('.subnav-item:has-text("店休與展延")'); await p.waitForTimeout(1200);
  await p.screenshot({path:OUT+'d1-page.png'});
  const rows=await p.$$eval('.clx-row b',els=>els.map(e=>e.textContent));
  ok('桌機主管：清單讀到兩場（由設定讀取）', rows.join()==='員工旅遊,測試第二場', rows.join());
  await p.click('.clx-row:nth-of-type(1) >> text=預覽展延').catch(async()=>{ await p.click('text=預覽展延'); });
  await p.waitForTimeout(1200);
  await p.screenshot({path:OUT+'d2-preview.png'});
  const cells=await p.$$eval('.clx-cell b',els=>els.map(e=>e.textContent));
  ok('預覽分開顯示課程券、自主訓練、待核對', cells.join()==='3,2,7', cells.join());
  await p.keyboard.press('Escape'); await p.waitForTimeout(400);
  ok('Esc 關掉預覽，沒有寫入', psql("select count(*) from closure_extensions").trim()==='0');
  await p.click('text=預覽展延'); await p.waitForTimeout(1000);
  await p.click('#clx-go'); await p.waitForTimeout(1500);
  await p.screenshot({path:OUT+'d3-after.png'});
  ok('確認後：員工旅遊已展延 5 張', psql("select count(*) from closure_extensions").trim()==='5');
  const st=await p.$$eval('.clx-st',els=>els.map(e=>e.textContent));
  ok('清單顯示已展延', st[0]&&st[0].includes('已展延 5 張'), st.join('|'));
  /* 第二場：連鎖票 */
  await p.click('text=預覽展延'); await p.waitForTimeout(1000);
  await p.screenshot({path:OUT+'d4-preview2.png'});
  const txt=await p.textContent('.modal');
  ok('第二場預覽：01/18 → 01/25（第一場展延後才納入）', txt.includes('01/18 → 01/25'));
  await p.keyboard.press('Escape');
  await p.evaluate(()=>navTo('calendar','g_booking')); await p.waitForTimeout(1500);
  ok('桌機主管：行事曆的〔臨時停課〕原入口還在', await p.$$eval('button',bs=>bs.some(b=>b.textContent.trim()==='臨時停課')));
  await p.screenshot({path:OUT+'d8-calendar.png'});
  ok('桌機無錯誤', errs.filter(e=>!/offline|Failed to fetch|liff|QRCode|html2canvas|jspdf/i.test(e)).length===0, errs.slice(0,3).join(' | '));
  await ctx.close();
  /* 桌機・櫃檯 */
  ({p,ctx}=await open(b,1440,900,'zz-fd','front_desk',false));
  await p.evaluate(()=>selectGroup('g_supervisor')); await p.waitForTimeout(800);
  const subs2=await p.$$eval('.subnav-item',els=>els.map(e=>e.textContent.trim()));
  ok('桌機櫃檯：班表裡沒有店休與展延', !subs2.includes('店休與展延') && subs2.includes('排班表'), JSON.stringify(subs2));
  await p.screenshot({path:OUT+'d5-frontdesk.png'});
  await ctx.close();
  /* 手機・主管 */
  ({p,ctx,errs}=await open(b,390,844,'zz-mgr','coach',true));
  await p.evaluate(()=>{ navTo('coach_today'); });
  await p.waitForTimeout(600);
  await p.evaluate(()=>toggleAcctMenu({stopPropagation(){}})); await p.waitForTimeout(900);
  const vis=await p.evaluate(()=>getComputedStyle(document.getElementById('acct-closure')).display);
  ok('手機主管：右上選單有店休與展延', vis!=='none', vis);
  await p.screenshot({path:OUT+'m1-drawer.png'});
  await p.click('#acct-closure'); await p.waitForTimeout(1200);
  await p.screenshot({path:OUT+'m2-page.png',fullPage:true});
  const bn=await p.$$eval('#bottom-nav .bn-lb',els=>els.map(e=>e.textContent));
  ok('手機：底部分頁沒有多一格', !bn.includes('店休與展延'), bn.join());
  await p.click('text=預覽展延'); await p.waitForTimeout(1200);
  await p.screenshot({path:OUT+'m3-preview.png'});
  /* 送出後回應掉了：只查不重送 */
  failNext=true;
  await p.click('#clx-go'); await p.waitForTimeout(1500);
  await p.screenshot({path:OUT+'m4-noresp.png'});
  const t2=await p.textContent('.modal');
  ok('回應掉了：顯示沒有收到回應、沒有自動重送', t2.includes('沒有收到回應') && psql("select count(*) from closure_ops").trim()==='2');
  await p.click('.modal >> text=查詢結果'); await p.waitForTimeout(1500);
  ok('查詢結果：找到那次操作，第二場已展延', psql("select status from closure_periods where title='測試第二場'").trim()==='extended');
  await p.screenshot({path:OUT+'m5-checked.png'});
  ok('手機無錯誤', errs.filter(e=>!/offline|Failed to fetch|liff|QRCode|html2canvas|jspdf/i.test(e)).length===0, errs.slice(0,3).join(' | '));
  await ctx.close();
  /* 手機・櫃檯 */
  ({p,ctx}=await open(b,390,844,'zz-fd','front_desk',false));
  await p.evaluate(()=>toggleAcctMenu({stopPropagation(){}})); await p.waitForTimeout(900);
  const vis2=await p.evaluate(()=>getComputedStyle(document.getElementById('acct-closure')).display);
  ok('手機櫃檯：選單沒有店休與展延', vis2==='none', vis2);
  await p.screenshot({path:OUT+'m6-fd-drawer.png'});
  await ctx.close();
  /* 停用主管舊頁 */
  psql("select set_config('test.uid','00000000-0000-0000-0000-00000000000b',false); select fn_closure_save(null,'planned','停用測試','2027-03-01','2027-03-02');");
  ({p,ctx}=await open(b,1440,900,'zz-old','coach',true));
  await p.evaluate(()=>navTo('closure_ext')); await p.waitForTimeout(1200);
  await p.click('.clx-row:has-text("停用測試") >> text=預覽展延'); await p.waitForTimeout(1200);
  psql("update employees set status='inactive' where id='zz-old'");
  await p.click('#clx-go'); await p.waitForTimeout(1200);
  const toast=await p.textContent('#toast').catch(()=>'');
  ok('主管停用後舊頁按確認被擋', toast.includes('沒有權限') && psql("select status from closure_periods where title='停用測試'").trim()==='scheduled', toast);
  await p.screenshot({path:OUT+'d6-disabled.png'});
  await ctx.close();
  fs.writeFileSync(OUT+'results.json',JSON.stringify(results,null,1));
})();
