/* 訓練紀錄 0900＋通知 1015 同時套用（combo 1030）：從畫面上看得到的入口進，不點已讀、不按儲存。 */
const H=require('/tmp/rs/h.js'); const fs=require('fs'); const OUT='/tmp/rs/comboout'; fs.mkdirSync(OUT,{recursive:true});
const PG=[['會員首頁','member',null,'prod'],['會員訓練紀錄','member','bottom:mem_training','tr'],['會員通知','member','bell','nt'],['會員我的票券','member','bottom:mem_tickets','prod'],['教練首頁','coach',null,'prod'],['櫃檯首頁','desk',null,'prod'],['管理員首頁','admin',null,'prod']];
const SC=[['手機375',375,667,2,true],['手機390',390,844,3,true],['手機橫844',844,390,3,true],['桌機1366',1366,900,1,false],['Win150窄窗560',560,700,1.5,false]];
const PORT={combo:8237,prod:8216,tr:8235,nt:8236};
(async()=>{ const rep=[];
for(const [sn,w,h,dsf,mob] of SC) for(const [pn,role,entry,ref] of PG){
 if(role==='member'&&false) continue;
 for(const k of ['combo',ref]){
  const fx=pn.includes('訓練')?'/home/user/qa/fx-tr.js':'/home/user/qa/fx-noti.js';
  const {page}=await H.open(role,w,{port:PORT[k],height:h,dsf:Math.min(dsf,2),mobile:mob,fixtures:fx,time:'2026-12-26T09:45:00+08:00'});
  await page.waitForTimeout(1800);
  let ok=true;
  if(entry==='bell') ok=await page.evaluate(()=>{const b=[...document.querySelectorAll('[onclick]')].find(b=>b.offsetParent&&/openTopNotifications/.test(b.getAttribute('onclick'))&&b.getBoundingClientRect().top<64); if(!b) return false; b.click(); return true;});
  else if(entry&&entry.startsWith('bottom:')){ const t=entry.slice(7); ok=await page.evaluate(t=>{const b=[...document.querySelectorAll('[onclick]')].find(b=>b.offsetParent&&new RegExp(t).test(b.getAttribute('onclick'))&&(b.getBoundingClientRect().top>innerHeight-100||b.closest('.sidenav,nav'))); if(!b) return false; b.click(); return true;},t); }
  await page.waitForTimeout(2000);
  const cur=await page.evaluate(()=>typeof CUR_PAGE!=='undefined'?CUR_PAGE:'?');
  await page.evaluate(()=>{const v=[...document.querySelectorAll('*')].filter(e=>e.children.length===0&&/26122[56]\.\d{4}/.test(e.textContent)); v.forEach(e=>e.style.visibility='hidden');});
  await page.screenshot({path:`${OUT}/${sn}-${pn}-${k}.png`});
  rep.push({sn,pn,k,entry:ok,cur}); await page.context().close(); }
}
fs.writeFileSync(OUT+'/rep.json',JSON.stringify(rep)); await H.close(); })();
