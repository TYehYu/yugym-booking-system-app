const H=require('/home/user/qa/dcmp/harness.js');
const MUA='Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1';
const V={old:[8211,'舊正式1910'],g1b:[8215,'G1b接1910'],new:[8214,'展示稿2000']}, OUT='/tmp/g1dH';
const st=()=>{ const q=s=>[...document.querySelectorAll(s)].find(e=>e.getClientRects().length); const y=s=>{const e=q(s); return e?Math.round(e.getBoundingClientRect().top):'—';}; const sb=q('#mem-selfbar'); const lim=sb?Math.round(sb.getBoundingClientRect().top):innerHeight;
  const card=q('#content .admh2-body [onclick^="memh2Tap"]'); let vis='—'; if(card){ const r=card.getBoundingClientRect(); const btn=card.querySelector('button, .a2-ck, [class*="ck"]'); vis=`今天課卡頂 y${Math.round(r.top)}，可視到 y${lim}`+(btn?`，簽到鈕中心 y${Math.round(btn.getBoundingClientRect().top+btn.getBoundingClientRect().height/2)}`:''); }
  return {h1:y('.mh2-h1'),發票:y('.mh2-invpref'),下一堂:y('.mh2-next'),接下來:y('.mh2-up-h'),週列:y('.a2-week'),今天課卡:vis}; };
(async()=>{
 for(const [fx,fl] of [['g1b-n4','4堂'],['g1b-n0','0堂'],['g1b-n1','1堂']]) for(const [w,h,tag] of [[375,667,'375x667'],[390,844,'390x844'],[844,390,'橫式844x390'],[820,1180,'iPad820']]) for(const v of ['old','g1b','new']){
  if(fl!=='4堂' && tag!=='375x667') continue;
  const {page,ctx,errs}=await H.open('member',w,{port:V[v][0],height:h,mobile:true,ua:w<820?MUA:undefined,fixtures:`/home/user/qa/fixtures-${fx}.js`}); await page.waitForTimeout(1800); await page.evaluate(()=>{try{closeModal();}catch(_){}}); await page.waitForTimeout(500);
  const db0=await page.evaluate(()=>JSON.stringify(window.__FAKE_DB)); const r=await page.evaluate(st);
  await page.screenshot({path:`${OUT}/${fl}-${tag}-首屏__${V[v][1]}.png`});
  let op='';
  if(fl==='4堂'&&tag==='375x667'){ await page.screenshot({path:`${OUT}/${fl}-${tag}-整頁__${V[v][1]}.png`,fullPage:true});
    const c1=await page.evaluate(()=>{ const e=[...document.querySelectorAll('#content .admh2-body [onclick^="memh2Tap"]')].find(e=>e.getClientRects().length); if(!e) return false; e.click(); return true; }); await page.waitForTimeout(1200);
    const t1=await page.evaluate(()=>{ const m=[...document.querySelectorAll('.mtp, #mem-task-pop, #bk-card-pop')].find(e=>e.getClientRects().length); return m?m.innerText.replace(/\s+/g,' ').slice(0,50):'無'; }); await page.screenshot({path:`${OUT}/${fl}-${tag}-點今天課卡__${V[v][1]}.png`});
    await page.evaluate(()=>{ try{bkUserClose();}catch(_){} try{closeModal();}catch(_){} const x=document.querySelector('#mem-task-pop .mtp-x, .mtp-x'); x&&x.click(); }); await page.waitForTimeout(600);
    const c2=await page.evaluate(()=>{ const e=document.querySelector('.mh2-next'); if(!e||!e.getClientRects().length) return false; e.scrollIntoView({block:'center'}); e.click(); return true; }); await page.waitForTimeout(1200);
    const t2=await page.evaluate(()=>{ const m=[...document.querySelectorAll('.mtp, #mem-task-pop, #bk-card-pop')].find(e=>e.getClientRects().length); return m?m.innerText.replace(/\s+/g,' ').slice(0,50):'無'; });
    if(c2) await page.screenshot({path:`${OUT}/${fl}-${tag}-點下一堂課__${V[v][1]}.png`});
    op=` 點今天課卡:${c1}→${t1} | 點下一堂:${c2}→${t2}`; }
  const db1=await page.evaluate(()=>JSON.stringify(window.__FAKE_DB));
  console.log(fl,tag,v,JSON.stringify(r)+op,db0===db1?'資料不變':'⚠','pe',errs.filter(e=>e.startsWith('pageerror')).length); await ctx.close(); }
 await H.close(); })();
