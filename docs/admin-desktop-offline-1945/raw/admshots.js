/* 正式 1945 管理員桌機離線預覽：從畫面上看得到的入口進，只開畫面和視窗，不按任何儲存／送出。 */
const { chromium } = require('playwright-core'); const C=require('@sparticuz/chromium'); const fs=require('fs');
const OUT='/tmp/rs/adm/shots'; fs.mkdirSync(OUT,{recursive:true});
(async()=>{ const b=await chromium.launch({executablePath:await C.executablePath(),args:C.args,headless:true});
 const ctx=await b.newContext({viewport:{width:1366,height:900},timezoneId:'Asia/Taipei'}); const p=await ctx.newPage(); const errs=[]; p.on('pageerror',e=>errs.push(e.message));
 await p.goto('http://127.0.0.1:8238/admin-desktop-1945-nofont.html'); await p.waitForTimeout(3500);
 const click=async(re,sel)=>p.evaluate(([re,sel])=>{const b=[...document.querySelectorAll(sel||'[onclick]')].find(e=>e.offsetParent&&new RegExp(re).test(e.getAttribute('onclick')||'')); if(!b) return false; b.click(); return true;},[re,sel]);
 const shot=async(n)=>{ await p.waitForTimeout(1500); await p.evaluate(()=>{ [...document.querySelectorAll('div')].filter(d=>/快速場景（會重新整理）/.test(d.textContent)&&getComputedStyle(d).position==='fixed').forEach(d=>d.remove()); }); await p.screenshot({path:`${OUT}/${n}.png`}); const t=await p.evaluate(()=>({page:CUR_PAGE,modal:!!document.querySelector('.modal-bg.show,.modal.show,.modal-backdrop:not([hidden]),[role=dialog]')})); console.log(n,JSON.stringify(t)); };
 const closeModal=async()=>{ await p.keyboard.press('Escape'); await p.waitForTimeout(400); await p.evaluate(()=>{ try{ if(typeof closeModal==='function') closeModal(); }catch(_){} }); await p.waitForTimeout(500); };
 await p.evaluate(()=>{ const b=[...document.querySelectorAll('button')].find(b=>b.offsetParent&&b.textContent.trim()==='知道了'); b&&b.click(); }); await p.waitForTimeout(600);
 await shot('01-首頁總覽');
 console.log(await click("selectGroup\\('g_booking'\\)")); await shot('02-預約管理-行事曆（營業前與打烊格）');
 console.log(await click("openCloseDayModal\\(")); await shot('03-預約管理-臨時停課視窗（只開不送）'); await closeModal();
 console.log(await click("onEvClick\\(event,'BK-")); await shot('04-預約管理-課卡明細（只看）'); await closeModal();
 console.log(await click("selectGroup\\('g_admin'\\)")); await p.waitForTimeout(1200); console.log(await click("staffHubMode\\('insurance'\\)")); await shot('05-管理員-員工管理-勞健保');
 console.log(await click("selectGroup\\('g_supervisor'\\)")); await shot('06-班表-排班表');
 console.log(await click("navToTab\\('hr08_review'")); await shot('07-班表-留停待核事項');
 console.log('errs',errs.slice(0,5)); await b.close(); })();
