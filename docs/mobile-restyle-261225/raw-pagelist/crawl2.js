/* 五角色手機頁面清單（第二版）：入口只認
   底部導覽（onclick 以 navTo( 開頭、在畫面最下方）、頂欄的通知/公告、帳號選單、首頁內會換頁的連結（navTo/set…Tab/goto…）。
   點進去記錄落點；回來的方式用 App 自己的：開了視窗就按視窗裡的關閉鍵（✕/關閉/返回），沒有視窗就按底部導覽的首頁那一格。
   另記：實體返回鍵（history.back）在兩版都直接離開 App。不點視窗裡其他按鈕、不送出。 */
const H=require('/tmp/rs/h.js'); const fs=require('fs');
const SKIP=/登出|上傳大頭照|更新畫面|修改密碼|今日運勢|doLogout|acctPhotoPick|dashManualRefresh|openChangePassword|drawFortune/;
const VER=(process.env.VER||'old:8216,new:8233').split(',').map(x=>x.split(':'));
const ROLES=(process.env.ROLES||'member').split(',');
(async()=>{ const out=[];
for(const role of ROLES) for(const [k,port] of VER){
 const {page}=await H.open(role,390,{port:+port,height:844,mobile:true,fixtures:(process.env.FX||'/home/user/qa/fx-pp-recs.js'),time:'2026-12-26T09:45:00+08:00'});
 await page.waitForTimeout(1800);
 const home=await page.evaluate(()=>CUR_PAGE);
 const state=()=>page.evaluate(()=>{ const vis=e=>e&&e.offsetParent!==null;
   const mo=[...document.querySelectorAll('.modal-overlay.open,.modal-overlay.show,.pp-sheet,#salary-sheet-ov.open,.modal')].find(e=>vis(e)&&e.getBoundingClientRect().height>80);
   const t=mo?(mo.querySelector('.modal-title,.pp-title,.sheet-title,h2,h3')||{}).textContent:null;
   const C=document.getElementById('content'); const h=C&&C.querySelector('h1,.rs3-h1,.ph-title,.card-title');
   return {page:(typeof CUR_PAGE!=='undefined'?CUR_PAGE:'(離開App)'), modal:mo?((t||'').trim().replace(/\s+/g,' ').slice(0,24)||'(視窗)'):null, head:h?h.textContent.trim().replace(/\s+/g,' ').slice(0,24):''}; });
 const collect=()=>page.evaluate(()=>{ const vis=e=>e.offsetParent!==null; const H=innerHeight; const L=[];
   document.querySelectorAll('[onclick]').forEach(b=>{ if(!vis(b)) return; const r=b.getBoundingClientRect(); const oc=(b.getAttribute('onclick')||'').trim(); const tx=(b.getAttribute('aria-label')||b.textContent||'').trim().replace(/\s+/g,'').slice(0,14);
     if((r.top>H-100||b.closest('.sidenav')) && /^(navTo\(|openMoreMenu|navKey)/.test(oc)) L.push([b.closest('.sidenav')?'上方導覽':'底部導覽',tx,oc]);
     else if(r.top<64 && /openTopNotifications|openWhatsNew|toggleAcctMenu|toggleButlerPop/.test(oc)) L.push(['頂欄',tx,oc]);
     else if(b.closest('#content') && /(^|;)\s*(navTo\(|set\w*Tab\(|goto\w*\(|go\w+\()/.test(oc)) L.push(['首頁內連結',tx,oc]); });
   const s=new Set(); return L.filter(e=>!s.has(e[2])&&s.add(e[2])); });
 let entries=await collect();
 const acctBtn=entries.find(e=>/toggleAcctMenu/.test(e[2]));
 if(acctBtn){ await page.evaluate(()=>{[...document.querySelectorAll('[onclick]')].find(b=>b.offsetParent&&/toggleAcctMenu/.test(b.getAttribute('onclick'))).click();}); await page.waitForTimeout(1200);
   const acct=await page.evaluate(()=>{const m=document.getElementById('tb-acct-menu'); return m?[...m.querySelectorAll('[onclick]')].filter(b=>b.offsetParent).map(b=>['帳號選單',b.textContent.trim().replace(/\s+/g,'').slice(0,16),b.getAttribute('onclick')]):[];});
   await page.evaluate(()=>{try{closeAcctMenu();}catch(_){}}); await page.waitForTimeout(400);
   entries=entries.filter(e=>!/toggleAcctMenu/.test(e[2])).concat(acct); }
 const isNav=e=>/導覽$/.test(e[0]); const homeNav=entries.find(e=>isNav(e)&&e[2].indexOf("'"+home+"'")>=0) || entries.find(isNav);
 for(const [where,tx,oc] of entries){
   if(SKIP.test(tx)||SKIP.test(oc)){ out.push({role,k,where,tx,oc,skip:true}); continue; }
   if(where==='帳號選單'){ await page.evaluate(()=>{[...document.querySelectorAll('[onclick]')].find(b=>b.offsetParent&&/toggleAcctMenu/.test(b.getAttribute('onclick'))).click();}); await page.waitForTimeout(1000); }
   const found=await page.evaluate(([w,oc])=>{ const root=w==='帳號選單'?document.getElementById('tb-acct-menu'):document; const b=[...root.querySelectorAll('[onclick]')].find(b=>b.offsetParent&&(b.getAttribute('onclick')||'').trim()===oc); if(!b) return false; b.click(); return true; },[where,oc]);
   await page.waitForTimeout(2000);
   const go=found?await state():null;
   // 用 App 自己的方式回來
   let how='';
   if(go&&go.modal){ how=await page.evaluate(()=>{ const vis=e=>e&&e.offsetParent!==null; const mo=[...document.querySelectorAll('.modal-overlay.open,.modal-overlay.show,.pp-sheet,#salary-sheet-ov.open,.modal')].find(e=>vis(e)&&e.getBoundingClientRect().height>80);
       const c=mo&&[...mo.querySelectorAll('button,[onclick]')].find(b=>vis(b)&&(/^(✕|×|關閉|返回|取消|‹)/.test(b.textContent.trim())||/close|Close|ppClose|closeModal|sheet-close|pp-x/.test((b.getAttribute('onclick')||'')+' '+b.className)));
       if(c){ const t=c.textContent.trim().slice(0,6)||c.className.slice(0,12); c.click(); return '按視窗的「'+t+'」'; } return '視窗沒有關閉鍵'; }); await page.waitForTimeout(1200); }
   let st=await state();
   if(st.page!==home && !st.modal && homeNav){ await page.evaluate(oc=>{ const b=[...document.querySelectorAll('[onclick]')].find(b=>b.offsetParent&&(b.getAttribute('onclick')||'').trim()===oc); b&&b.click(); },homeNav[2]); await page.waitForTimeout(1600); how+=(how?'再':'')+'按'+(homeNav[0]==='上方導覽'?'上方':'底部')+'「'+homeNav[1]+'」'; st=await state(); }
   out.push({role,k,where,tx,oc:oc.slice(0,70),found,go,how,back:st,home});
   if(st.page!==home||st.modal){ await page.evaluate(h=>{ try{closeModal();}catch(_){} try{ppClose&&ppClose();}catch(_){} navTo(h); },home); await page.waitForTimeout(1500); }
 }
 // 實體返回鍵：從首頁點第一個底部導覽到別頁，再 history.back
 console.log(role,k,'入口',entries.length); await page.context().close(); }
fs.writeFileSync(process.env.OUT,JSON.stringify(out,null,1)); await H.close(); })();
