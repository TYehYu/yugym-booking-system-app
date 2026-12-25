const H=require('/home/user/qa/dcmp/harness.js');
const MUA='Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1';
const PORT=+process.env.PORT||8199;
const leaf=()=>{ const out={}; for(const e of document.querySelectorAll('body *')){ if(!e.getClientRects().length) continue; const t=[...e.childNodes].filter(n=>n.nodeType===3).map(n=>n.textContent).join('').trim(); if(!t) continue; const cs=getComputedStyle(e); const k=(e.className&&typeof e.className==='string'?e.className.split(' ')[0]:e.tagName)+'「'+t.slice(0,14)+'」'; out[k]=cs.color+' '+cs.fontSize+' w'+cs.fontWeight; } return out; };
(async()=>{ const R={};
 for(const pg of ['home','tickets']) for(const [w,h] of [[390,844],[375,667]]){
  const {page,ctx}=await H.open('member',w,{port:PORT,height:h,mobile:true,ua:MUA,fixtures:'/home/user/qa/fixtures-mfp.js'}); await page.waitForTimeout(1800); await page.evaluate(()=>{try{closeModal();}catch(_){}}); await page.waitForTimeout(400);
  if(pg==='tickets'){ await page.evaluate(()=>{ const e=[...document.querySelectorAll('#bottom-nav .bn-item')].find(e=>e.getClientRects().length&&/票券/.test(e.textContent)); e&&e.click(); }); await page.waitForTimeout(1400); }
  R[pg+w]=await page.evaluate(leaf); await ctx.close(); }
 for(const pg of ['home','tickets']){ console.log('--small',pg,Object.keys(R[pg+375]).length); for(const [k,v] of Object.entries(R[pg+375])) if(parseFloat(v.match(/\) ([\d.]+)px/)[1])<=13) console.log('   ',k,v,'| 390',R[pg+390][k]||'—'); } for(const pg of ['home','tickets']){ const a=R[pg+390], b=R[pg+375]; console.log('==',pg); for(const k of Object.keys(b)) if(a[k]&&a[k].split(')')[0]!==b[k].split(')')[0]) console.log('  字色不同',k,'390:',a[k],'375:',b[k]);
   for(const k of Object.keys(b)){ const m=b[k].match(/rgb\((\d+), (\d+), (\d+)\)/); if(m&&+m[1]>150&&+m[2]>145&&+m[1]<230) console.log('  淡字375',k,b[k],'| 390',a[k]||'—'); } }
 await H.close(); })();
