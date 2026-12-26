const H=require('/tmp/rs/h.js');
(async()=>{ for(const w of [375,390]) for(const [k,port] of [['old',8216],['new',8236]]){
 const {page}=await H.open('member',w,{port,height:w===375?667:844,mobile:true,fixtures:'/home/user/qa/fx-noti.js',time:'2026-12-26T09:45:00+08:00'});
 await page.waitForTimeout(1800); await page.evaluate(()=>[...document.querySelectorAll('[onclick]')].find(b=>b.offsetParent&&/openTopNotifications/.test(b.getAttribute('onclick'))).click()); await page.waitForTimeout(2200);
 const m=async()=>page.evaluate(()=>{ const bars=[...document.querySelectorAll('body *')].filter(e=>{const s=getComputedStyle(e); const r=e.getBoundingClientRect(); return (s.position==='fixed'||s.position==='sticky')&&r.top>innerHeight*0.5&&r.height>40;}).map(e=>e.getBoundingClientRect().top); const lim=Math.min(...bars,innerHeight);
   const items=[...document.querySelectorAll('#content .list-item')]; const last=items[items.length-1]; const lt=last?last.querySelector('.li-body>div:last-child').getBoundingClientRect():null;
   return {浮動列上緣:Math.round(lim), 完整則數:items.filter(i=>i.getBoundingClientRect().bottom<=lim).length, 最後一則時間底:lt?Math.round(lt.bottom):null, 時間看得到:lt?lt.bottom<=lim:null}; });
 const top=await m(); await page.evaluate(()=>window.scrollTo(0,document.documentElement.scrollHeight)); await page.waitForTimeout(500); const end=await m();
 console.log(w,k,'開頭',JSON.stringify({浮動列上緣:top.浮動列上緣,完整則數:top.完整則數}),'到底',JSON.stringify({最後一則時間底:end.最後一則時間底,浮動列上緣:end.浮動列上緣,看得到:end.時間看得到}));
 await page.context().close(); } await H.close(); })();
