const H=require('/home/user/qa/dcmp/harness.js');
const MUA='Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1';
const V={old:[8190,'舊'],new:[8196,'新']}, OUT='/tmp/mfpshot', FX='/home/user/qa/fixtures-mfp.js';
const W=+(process.env.W||390), HH=+(process.env.HH||844), ONLY=(process.env.ONLY||'').split(',').filter(Boolean);
const pe=errs=>errs.filter(e=>e.startsWith('pageerror')).length;
const scroller=()=>{ const c=document.querySelector('.content'); if(c&&c.scrollHeight>c.clientHeight+4) return '.content'; const d=document.scrollingElement; return (d.scrollHeight>innerHeight+4)?null:'NONE'; };
async function segs(page,base){ const sel=await page.evaluate(scroller); if(sel==='NONE'){ await page.screenshot({path:`${base}-段1.png`}); return 1; }
  const n=await page.evaluate(sel=>{ const e=sel?document.querySelector(sel):document.scrollingElement; return Math.max(1,Math.ceil((e.scrollHeight-40)/(e.clientHeight*0.85))); },sel);
  for(let i=0;i<Math.min(n,6);i++){ await page.evaluate(([sel,i])=>{ const e=sel?document.querySelector(sel):document.scrollingElement; e.scrollTop=Math.round(i*e.clientHeight*0.85); },[sel,i]); await page.waitForTimeout(450); await page.screenshot({path:`${base}-段${i+1}.png`}); }
  await page.evaluate(sel=>{ const e=sel?document.querySelector(sel):document.scrollingElement; e.scrollTop=0; },sel); return Math.min(n,6); }
const close=async page=>{ await page.evaluate(()=>{ try{closeModal();}catch(_){} try{memTaskClose();}catch(_){} try{closeAcctMenu();}catch(_){} try{bkUserClose();}catch(_){} }); await page.waitForTimeout(400); };
const STEPS=[
 ['01-我的預約',async(p,v)=>({segs:await segs(p,`${OUT}/01-我的預約__${v}`)})],
 ['02-點下一堂課開原課卡',async(p,v)=>{ const ok=await p.evaluate(()=>{ const e=document.querySelector('.mh2-next')||document.querySelector('.memh2 .admh2-card'); if(!e) return false; e.click(); return true; }); await p.waitForTimeout(1200); await p.screenshot({path:`${OUT}/02-點下一堂課開原課卡__${v}.png`}); return {ok}; }],
 ['03-接下來的課點第二堂',async(p,v)=>{ const ok=await p.evaluate(()=>{ const e=document.querySelectorAll('.mh2-up')[1]; if(!e) return false; e.click(); return true; }); if(!ok) return {ok}; await p.waitForTimeout(1200); await p.screenshot({path:`${OUT}/03-接下來的課點第二堂__${v}.png`}); return {ok}; }],
 ['04-月曆點下週',async(p,v)=>{ await p.evaluate(()=>{ memh2PickDay(ymd(new Date(TODAY.getTime()+7*864e5))); }); await p.waitForTimeout(1200); await segs(p,`${OUT}/04-月曆點下週__${v}`); await p.evaluate(()=>memh2PickDay(ymd(TODAY))); await p.waitForTimeout(800); return {}; }],
 ['05-自主訓練列展開',async(p,v)=>{ const ok=await p.evaluate(()=>{ if(typeof memSelfBarToggle!=='function') return false; memSelfBarToggle(); return true; }); await p.waitForTimeout(900); await p.screenshot({path:`${OUT}/05-自主訓練列展開__${v}.png`}); if(ok){ await p.evaluate(()=>memSelfBarToggle()); await p.waitForTimeout(500);} return {ok}; }],
 ['06-自主訓練選時段視窗',async(p,v)=>{ await p.evaluate(()=>{ try{ memh2SelfSlots(); }catch(_){} }); await p.waitForTimeout(1500); await p.screenshot({path:`${OUT}/06-自主訓練選時段視窗__${v}.png`}); return {}; }],
 ['07-我的票券',async(p,v)=>{ await p.click('#bottom-nav .bn-item[data-key="mem_tickets"]'); await p.waitForTimeout(1500); return {segs:await segs(p,`${OUT}/07-我的票券__${v}`)}; }],
 ['08-訓練紀錄',async(p,v)=>{ await p.click('#bottom-nav .bn-item[data-key="mem_training"]'); await p.waitForTimeout(1500); const r={segs:await segs(p,`${OUT}/08-訓練紀錄__${v}`)}; await p.click('#bottom-nav .bn-item[data-key="mem_bookings"]'); await p.waitForTimeout(1200); return r; }],
 ['07b-我的票券分頁',async(p,v)=>{ await p.click('#bottom-nav .bn-item[data-key="mem_tickets"]'); await p.waitForTimeout(1400); const out=[];
    for(const t of ['團體課','自主訓練']){ const ok=await p.evaluate(t=>{ const e=[...document.querySelectorAll('button,[onclick]')].filter(e=>e.getClientRects().length).find(e=>(e.innerText||'').trim()===t); if(!e) return false; e.click(); return true; },t); await p.waitForTimeout(1200); out.push(t+':'+ok); if(ok) await segs(p,`${OUT}/07-我的票券-${t}__${v}`); }
    return {out}; }],
 ['08b-訓練紀錄明細',async(p,v)=>{ await p.click('#bottom-nav .bn-item[data-key="mem_training"]'); await p.waitForTimeout(1400); const ok=await p.evaluate(()=>{ const e=[...document.querySelectorAll('[onclick]')].filter(e=>e.getClientRects().length).find(e=>/2026\/12\/11/.test(e.innerText||'')); if(!e) return false; e.click(); return true; }); await p.waitForTimeout(1300); await segs(p,`${OUT}/08-訓練紀錄明細__${v}`); await p.click('#bottom-nav .bn-item[data-key="mem_bookings"]').catch(()=>{}); await p.waitForTimeout(1200); return {ok}; }],
 ['09-通知',async(p,v)=>{ await p.evaluate(()=>openTopNotifications()); await p.waitForTimeout(1200); await p.screenshot({path:`${OUT}/09-通知__${v}.png`}); return {}; }],
 ['10-帳號選單',async(p,v)=>{ await p.evaluate(()=>toggleAcctMenu({stopPropagation(){}})); await p.waitForTimeout(800); await p.screenshot({path:`${OUT}/10-帳號選單__${v}.png`}); return {items:await p.evaluate(()=>[...document.querySelectorAll('.tb-acct-item')].filter(e=>e.getClientRects().length).map(e=>e.innerText.trim()).join('、'))}; }],
 ['11-個人資料',async(p,v)=>{ await p.evaluate(()=>openProfileByRole()); await p.waitForTimeout(1300); await p.screenshot({path:`${OUT}/11-個人資料__${v}.png`}); return {}; }],
 ['12-發票設定',async(p,v)=>{ await p.evaluate(()=>invPrefModal(SESSION.id,()=>{})); await p.waitForTimeout(1300); await p.screenshot({path:`${OUT}/12-發票設定__${v}.png`}); return {}; }],
];
(async()=>{ const tag=W===390?'':`-${W}`;
 for(const v of ['old','new']){
  const {page,ctx,errs}=await H.open('member',W,{port:V[v][0],height:HH,mobile:true,ua:MUA,fixtures:FX}); await page.waitForTimeout(1800); await close(page);
  const db0=await page.evaluate(()=>JSON.stringify(window.__FAKE_DB)); const log=[];
  for(const [name,fn] of STEPS){ if(ONLY.length&&!ONLY.includes(name.slice(0,2))) continue;
    try{ const r=await fn(page,V[v][1]+tag); log.push(name+':'+JSON.stringify(r).slice(0,120)); }catch(e){ log.push(name+':錯 '+String(e.message).slice(0,80)); }
    await close(page); }
  const db1=await page.evaluate(()=>JSON.stringify(window.__FAKE_DB));
  console.log(v,W,log.join('\n  '),'\n  ',db0===db1?'資料不變':'⚠資料變','pe',pe(errs),errs.filter(e=>e.startsWith('pageerror')).slice(0,2).join('|').slice(0,200)); await ctx.close(); }
 await H.close(); })();
