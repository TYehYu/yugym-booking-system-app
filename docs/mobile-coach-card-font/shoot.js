const H=require('/home/user/qa/dcmp/harness.js');
const MUA='Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1';
const V={old:[8211,'舊正式1910'],new:[8213,'候選1945']}, OUT='/tmp/g13H';
const m=()=>{ const q=s=>document.querySelector('#bk-card-pop '+s); const f=e=>{ if(!e) return '—'; const cs=getComputedStyle(e),r=e.getBoundingClientRect(); const a=getComputedStyle(e,'::after'); return cs.fontSize+'/'+cs.fontWeight+' '+cs.color+' 框'+Math.round(r.width)+'x'+Math.round(r.height)+(a.content&&a.content!=='none'?' 可按外框 inset '+a.inset:''); };
  return {course:f(q('.ash-course')),tk:f(q('.ash-mtkname')),x:f(q('.mtp-x')),note:f(q('.ash-mnote')),time:f(q('.ash-right')),hit:(()=>{ const e=q('.ash-mnote'); if(!e) return '—'; const r=e.getBoundingClientRect(); const el=document.elementFromPoint(r.left+r.width/2, r.top-8); return el&&(el===e||e.contains(el))?'上方8px點得到':'上方8px點不到'; })()}; };
(async()=>{ for(const [role,w,h,mob,FX,tag,via] of [['coach',390,844,true,'lv-reg-own','教練-390','home'],['coach',375,667,true,'lv-reg-own','教練-375','home'],['coach',820,1180,true,'lv-reg-own','教練-iPad820','home'],['manager',390,844,true,'lv-reg','店長-390','card'],['desk',390,844,true,'lv-reg','櫃檯-390','card'],['admin',390,844,true,'lv-reg','管理員-390','home']]) for(const v of ['old','new']){
  const {page,ctx,errs}=await H.open(role,w,{port:V[v][0],height:h,mobile:mob,ua:w<820?MUA:undefined,fixtures:`/home/user/qa/fixtures-${FX}.js`}); await page.waitForTimeout(1800); await page.evaluate(()=>{try{closeModal();}catch(_){}}); await page.waitForTimeout(400);
  const db0=await page.evaluate(()=>JSON.stringify(window.__FAKE_DB));
  if(via==='home') await page.evaluate(()=>{ const e=document.querySelector(`[onclick="admhCardTap(event,'BK-14')"]`); e&&e.click(); }); else await page.evaluate(async()=>{ await openCourseCard('BK-14', document.querySelector('[data-bkp-open="BK-14"]')||document.body); });
  await page.waitForTimeout(1300); const r=await page.evaluate(m);
  await page.screenshot({path:`${OUT}/${tag}-課卡__${V[v][1]}.png`});
  let closed='—'; if(role==='coach'&&w<820){ const ok=await page.evaluate(()=>{ const e=document.querySelector('#bk-card-pop .mtp-x'); if(!e) return false; const r=e.getBoundingClientRect(); const el=document.elementFromPoint(r.left-6, r.top+r.height/2); if(!(el===e||e.contains(el))) return 'x外6px點不到'; el.click(); return true; }); await page.waitForTimeout(700); closed=ok+' 課卡'+(await page.evaluate(()=>!!document.querySelector('#bk-card-pop .mtp-x'))?'仍在':'已關'); }
  const db1=await page.evaluate(()=>JSON.stringify(window.__FAKE_DB));
  console.log(tag,v,JSON.stringify(r),'關閉:',closed,db0===db1?'資料不變':'⚠','pe',errs.filter(e=>e.startsWith('pageerror')).length); await ctx.close(); }
 await H.close(); })();
