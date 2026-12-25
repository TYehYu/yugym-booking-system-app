const H=require('/home/user/qa/dcmp/harness.js');
const MUA='Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1';
const PORT=+process.env.PORT||8199, TAG=process.env.TAG||'舊正式1400', OUT=process.env.OUT||'/tmp/g10H', FX=process.env.FX||'/home/user/qa/fixtures-mfp.js';
require('fs').mkdirSync(OUT,{recursive:true});
const probe=()=>{ const out=[]; for(const e of document.querySelectorAll('#content *, #mem-selfbar *')){ if(!e.getClientRects().length) continue; const cs=getComputedStyle(e); const t=(e.innerText||'').trim(); if(!t) continue;
  const clip=(e.scrollWidth>e.clientWidth+1)&&(cs.overflow!=='visible'||cs.overflowX!=='visible'||cs.textOverflow==='ellipsis'); const ell=cs.textOverflow==='ellipsis'&&cs.whiteSpace==='nowrap';
  if(clip||(ell&&e.scrollWidth>e.clientWidth)) out.push((typeof e.className==='string'?e.className.split(' ')[0]:e.tagName)+'「'+t.replace(/\s+/g,' ').slice(0,30)+'」 寬'+e.clientWidth+'／需'+e.scrollWidth); }
  const cards=[...document.querySelectorAll('#content [onclick*="memh2Tap"], #content .a2-card, #content .mh2-up, #content .admh2-card')].filter(e=>e.getClientRects().length).map(e=>(e.innerText||'').replace(/\s+/g,' ').slice(0,60));
  return {clip:out,cards}; };
(async()=>{ for(const [w,h] of [[390,844],[375,667]]){
 const {page,ctx,errs}=await H.open('member',w,{port:PORT,height:h,mobile:true,ua:MUA,fixtures:FX}); await page.waitForTimeout(1800); await page.evaluate(()=>{try{closeModal();}catch(_){}}); await page.waitForTimeout(400);
 const db0=await page.evaluate(()=>JSON.stringify(window.__FAKE_DB));
 await page.screenshot({path:`${OUT}/會員-${w}-首頁__${TAG}.png`,fullPage:false});
 const r=await page.evaluate(probe);
 const db1=await page.evaluate(()=>JSON.stringify(window.__FAKE_DB));
 console.log(TAG,w,JSON.stringify(r,null,1),db0===db1?'資料不變':'⚠','pe',errs.filter(e=>e.startsWith('pageerror')).length); await ctx.close(); }
 await H.close(); })();
