const H=require('/home/user/qa/dcmp/harness.js');
const MUA='Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1';
const V={old:[8216,'舊正式1945'],new:[8217,'候選2015']}, OUT='/tmp/g1eH';
const st=()=>{ const q=s=>[...document.querySelectorAll(s)].find(e=>e.getClientRects().length); const sb=q('#mem-selfbar'); const lim=sb?Math.round(sb.getBoundingClientRect().top):innerHeight;
  const dn=q('.admh-bigdate .admh-dnum'); const kp=((q('.admh-bigrow')||{}).innerText||'').replace(/\s+/g,' ');
  const card=q('#content .admh2-body [onclick^="memh2Tap"]'); let c='無今天課卡'; if(card){ const r=card.getBoundingClientRect(); const btn=[...card.querySelectorAll('button,[class*="ck"]')].find(e=>e.getClientRects().length); const by=btn?Math.round(btn.getBoundingClientRect().top+btn.getBoundingClientRect().height/2):null; c=`課卡頂y${Math.round(r.top)} 簽到鈕中心y${by} 可視到y${lim} → ${by!==null&&by<lim?'第一屏看得到':'第一屏看不到'}`; }
  return {日期:dn?(dn.innerText+' '+getComputedStyle(dn).fontSize):'—',堂數:kp,下一堂:q('.mh2-next')?Math.round(q('.mh2-next').getBoundingClientRect().top):'—',今天課卡:c}; };
(async()=>{ for(const [fx,fl] of [['g1b-n4','4堂'],['g1b-n1','1堂']]) for(const [w,h,tag] of [[375,667,'375x667'],[390,844,'390x844']]) for(const v of ['old','new']){
  if(fl==='1堂'&&w===390) continue;
  const {page,ctx,errs}=await H.open('member',w,{port:V[v][0],height:h,mobile:true,ua:MUA,fixtures:`/home/user/qa/fixtures-${fx}.js`}); await page.waitForTimeout(1800); await page.evaluate(()=>{try{closeModal();}catch(_){}}); await page.waitForTimeout(500);
  const db0=await page.evaluate(()=>JSON.stringify(window.__FAKE_DB)); const r=await page.evaluate(st);
  await page.screenshot({path:`${OUT}/${fl}-${tag}-首屏__${V[v][1]}.png`}); await page.screenshot({path:`${OUT}/${fl}-${tag}-整頁__${V[v][1]}.png`,fullPage:true});
  const db1=await page.evaluate(()=>JSON.stringify(window.__FAKE_DB));
  console.log(fl,tag,v,JSON.stringify(r),db0===db1?'資料不變':'⚠','pe',errs.filter(e=>e.startsWith('pageerror')).length); await ctx.close(); }
 await H.close(); })();
