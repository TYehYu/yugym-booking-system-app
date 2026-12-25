const H=require('/home/user/qa/dcmp/harness.js');
const MUA='Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1';
const PORT=+process.env.PORT||8199, TAG=process.env.TAG||'舊正式1400', OUT='/tmp/g11H';
require('fs').mkdirSync(OUT,{recursive:true});
(async()=>{ for(const [w,h] of [[390,844],[375,667]]){
 const {page,ctx,errs}=await H.open('member',w,{port:PORT,height:h,mobile:true,ua:MUA,fixtures:'/home/user/qa/fixtures-mfp.js'}); await page.waitForTimeout(1800); await page.evaluate(()=>{try{closeModal();}catch(_){}}); await page.waitForTimeout(400);
 const db0=await page.evaluate(()=>JSON.stringify(window.__FAKE_DB));
 const ok=await page.evaluate(()=>{ const e=[...document.querySelectorAll('#content [onclick^="memh2Tap"]')].filter(e=>e.getClientRects().length).find(e=>/未開放/.test(e.innerText)); if(!e) return false; e.scrollIntoView({block:'center'}); e.click(); return true; }); await page.waitForTimeout(1300);
 const r=await page.evaluate(()=>{ const el=[...document.querySelectorAll('body *')].filter(e=>e.getClientRects().length&&/開放簽到/.test(e.textContent)&&e.children.length<12).sort((a,b)=>a.textContent.length-b.textContent.length)[0]; if(!el) return null; const box=el.getBoundingClientRect(); const cs=getComputedStyle(el); const bs=[...el.querySelectorAll('b,strong')].map(b=>b.textContent+'('+getComputedStyle(b).fontWeight+')'); let bg='',n=el; while(n&&(!bg||bg==='rgba(0, 0, 0, 0)')){bg=getComputedStyle(n).backgroundColor;n=n.parentElement;} return {cls:el.className,txt:el.innerText,fs:cs.fontSize,lh:cs.lineHeight,color:cs.color,bg,bold:bs,box:[box.x,box.y,box.width,box.height].map(Math.round),btn:[...document.querySelectorAll('button,[onclick]')].filter(e=>e.getClientRects().length&&/簽到|未開放|取消/.test(e.innerText)).map(e=>e.innerText.replace(/\s+/g,'')).slice(0,6)}; });
 await page.screenshot({path:`${OUT}/會員-${w}-未開放說明__${TAG}.png`});
 const db1=await page.evaluate(()=>JSON.stringify(window.__FAKE_DB));
 console.log(TAG,w,ok,JSON.stringify(r,null,1),db0===db1?'資料不變':'⚠','pe',errs.filter(e=>e.startsWith('pageerror')).length); await ctx.close(); }
 await H.close(); })();
