const H=require('/home/user/qa/dcmp/harness.js');
const MUA='Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1';
const V={old:[8199,'舊正式版1400'],new:[8201,'候選版1600']}, OUT='/tmp/lvJ';
const rows=()=>[...document.querySelectorAll('#modal-bg .ash-eirow, #modal-bg .ash-einote')].filter(e=>e.getClientRects().length).map(e=>(e.innerText||'').replace(/\s+/g,' ').trim().slice(0,40)+(e.getAttribute('onclick')?'':'(按不動)'));
const conf=()=>{ const m=document.querySelector('#modal-bg .modal'); if(!m) return '無'; const bt=[...m.querySelectorAll('button')].map(b=>b.innerText.trim()+(b.disabled?'(不能按)':'')).join('/'); return String(m.innerText).replace(/\s+/g,' ').slice(60,330)+' 〔鈕:'+bt+'〕'; };
const tap=(page,src)=>page.evaluate(src=>{ const r=new RegExp(src); const e=[...document.querySelectorAll('#modal-bg .ash-eirow, #modal-bg button')].filter(e=>e.getClientRects().length&&e.getAttribute('onclick')).find(e=>r.test((e.innerText||'').replace(/\s+/g,' ').trim())); if(!e) return false; e.click(); return true; }, src);
async function openEdit(page,role){ if(role==='admin'||role==='coach'){ await page.evaluate(()=>{ const e=document.querySelector(`[onclick="admhCardTap(event,'BK-14')"]`); e&&e.click(); }); }
  else await page.evaluate(async()=>{ await openCourseCard('BK-14', document.querySelector('[data-bkp-open="BK-14"]')||document.body); });
  await page.waitForTimeout(1200); return page.evaluate(()=>{ const e=document.querySelector(`#bk-card-pop [onclick="ashEditAsk('BK-14')"]`); if(!e) return false; e.click(); return true; }); }

const state=()=>({pop:!!document.querySelector('#bk-card-pop'),modal:(document.querySelector('#modal-bg .modal-title')||{}).innerText||'',page:location.hash});
(async()=>{
 for(const [role,w,h,lab] of (process.env.ONLYC?[['coach',390,844,'一般教練本人']]:[['manager',390,844,'店長'],['manager',375,667,'店長-375'],['admin',390,844,'管理員'],['coach',390,844,'一般教練本人']])) for(const v of ['old','new']){
  const {page,ctx,errs}=await H.open(role,w,{port:V[v][0],height:h,mobile:true,ua:MUA,fixtures:role==='coach'?'/home/user/qa/fixtures-lv-reg-own.js':'/home/user/qa/fixtures-lv-reg.js'}); await page.waitForTimeout(1500); await page.evaluate(()=>{try{closeModal();}catch(_){}}); await page.waitForTimeout(500);
  const db0=await page.evaluate(()=>JSON.stringify(window.__FAKE_DB));
  const ok=await openEdit(page,role); await page.waitForTimeout(900);
  if(!ok){ console.log('  卡上按鈕:',await page.evaluate(()=>[...document.querySelectorAll('#bk-card-pop [onclick], #bk-card-pop button, #bk-card-pop .bkd-cleave-ask')].map(e=>(e.innerText||'').trim().slice(0,20)+'→'+(e.getAttribute('onclick')||'').slice(0,40)).join(' | '))); await page.screenshot({path:`${OUT}/登記-${lab}-課卡__${V[v][1]}.png`}); }
  if(ok){ await tap(page,'^指派代課教練'); await page.waitForTimeout(900); }
  const r=await page.evaluate(rows);
  await page.screenshot({path:`${OUT}/登記-${lab}-代課與請假清單__${V[v][1]}.png`});
  let c='—', back='—';
  if(await tap(page,'^教練請假(?!｜)')){ await page.waitForTimeout(1300); c=await page.evaluate(conf); await page.screenshot({path:`${OUT}/登記-${lab}-確認視窗__${V[v][1]}.png`});
    await tap(page,'^返回$'); await page.waitForTimeout(800); back=JSON.stringify(await page.evaluate(state)); await page.screenshot({path:`${OUT}/登記-${lab}-按返回後__${V[v][1]}.png`}); }
  const db1=await page.evaluate(()=>JSON.stringify(window.__FAKE_DB));
  console.log(lab,v,'開調整:',ok,'\n  列:',JSON.stringify(r),'\n  確認:',c,'\n  返回後:',back,'\n ',db0===db1?'資料不變':'⚠資料變了','pe',errs.filter(e=>e.startsWith('pageerror')).length); await ctx.close(); }
 await H.close(); })();
