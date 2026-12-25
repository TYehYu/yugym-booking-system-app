const H=require('/home/user/qa/dcmp/harness.js');
const MUA='Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1';
(async()=>{ for(const [w,h] of [[390,844],[375,667]]){
 const {page,ctx,errs}=await H.open('member',w,{port:8199,height:h,mobile:true,ua:MUA,fixtures:'/home/user/qa/fixtures-mfp-longname.js'}); await page.waitForTimeout(1800); await page.evaluate(()=>{try{closeModal();}catch(_){}}); await page.waitForTimeout(400);
 const n=await page.evaluate(()=>[...document.querySelectorAll('#content [onclick^="memh2Tap"]')].filter(e=>e.getClientRects().length).length);
 for(let i=0;i<n;i++){ await page.evaluate(i=>{ try{bkUserClose();}catch(_){} try{closeModal();}catch(_){} const e=[...document.querySelectorAll('#content [onclick^="memh2Tap"]')].filter(e=>e.getClientRects().length)[i]; e.scrollIntoView({block:'center'}); e.click(); },i); await page.waitForTimeout(1200);
  const r=await page.evaluate(()=>{ const root=document.querySelector('#bk-card-pop')||document.querySelector('#modal-bg'); if(!root) return '無課卡'; const clip=[]; for(const e of root.querySelectorAll('*')){ if(!e.getClientRects().length) continue; const cs=getComputedStyle(e); const t=(e.innerText||'').trim(); if(t&&e.scrollWidth>e.clientWidth+1&&(cs.overflow!=='visible'||cs.textOverflow==='ellipsis')) clip.push(t.slice(0,25)+' '+e.clientWidth+'/'+e.scrollWidth); } return {txt:root.innerText.replace(/\s+/g,' ').slice(0,90),clip}; });
  await page.screenshot({path:`/tmp/g10H/會員-${w}-課卡${i+1}__舊正式1400-長姓名.png`});
  console.log(w,i+1,JSON.stringify(r)); }
 console.log('pe',errs.filter(e=>e.startsWith('pageerror')).length); await ctx.close(); }
 await H.close(); })();
