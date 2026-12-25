const H=require('/home/user/qa/dcmp/harness.js');
const MUA='Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1';
const V={old:[8199,'舊正式1400'],new:[8210,'候選1910']}, OUT='/tmp/ds2H', FX='/home/user/qa/fixtures-ordinary.js';
const sub=()=>{ const e=[...document.querySelectorAll('#content .page-head .ph-sub')].find(x=>x.getClientRects().length); return e?e.textContent.trim().slice(0,14)+'='+getComputedStyle(e).color:'—'; };
(async()=>{ for(const [role,w,h,mob,tag] of [['desk',375,667,true,'櫃檯-375'],['desk',390,844,true,'櫃檯-390'],['desk',820,1180,true,'櫃檯-iPad820'],['desk',1280,800,false,'櫃檯-桌機1280'],['admin',375,667,true,'管理員-375'],['manager',375,667,true,'店長-375'],['coach',375,667,true,'教練-375'],['member',375,667,true,'會員-375']]) for(const v of ['old','new']){
  const {page,ctx,errs}=await H.open(role,w,{port:V[v][0],height:h,mobile:mob,ua:(mob&&w<820)?MUA:undefined,fixtures:FX}); await page.waitForTimeout(1800); await page.evaluate(()=>{try{closeModal();}catch(_){}}); await page.waitForTimeout(500);
  const db0=await page.evaluate(()=>JSON.stringify(window.__FAKE_DB)); const r=[await page.evaluate(sub)];
  await page.screenshot({path:`${OUT}/${tag}-首頁__${V[v][1]}.png`});
  if(role==='desk'&&w<820) for(const k of ['member_search','fd_plans']){ const ok=await page.evaluate(k=>{ const e=[...document.querySelectorAll(`[data-key="${k}"]`)].find(e=>e.getClientRects().length); if(!e) return false; e.click(); return true; },k); await page.waitForTimeout(1200); await page.screenshot({path:`${OUT}/${tag}-${k}__${V[v][1]}.png`}); r.push(k+(ok?'':'(找不到)')+':'+await page.evaluate(sub)); }
  const db1=await page.evaluate(()=>JSON.stringify(window.__FAKE_DB));
  console.log(tag,v,r.join(' | '),db0===db1?'資料不變':'⚠','pe',errs.filter(e=>e.startsWith('pageerror')).length); await ctx.close(); }
 await H.close(); })();
