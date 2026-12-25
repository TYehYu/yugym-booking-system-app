const H=require('/home/user/qa/dcmp/harness.js');
const MUA='Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1';
const V={old:[8216,'舊正式1945'],new:[8217,'候選2015']}, OUT='/tmp/g1eA';
require('fs').mkdirSync(OUT,{recursive:true});
const probe=()=>{ const vis=e=>e&&e.getClientRects().length; const R=e=>{const r=e.getBoundingClientRect(); return {t:Math.round(r.top),b:Math.round(r.bottom),l:Math.round(r.left),r:Math.round(r.right)};};
  const sb=document.querySelector('#mem-selfbar'), bn=document.querySelector('#bottom-nav');
  const sbT=vis(sb)?R(sb).t:null, bnT=vis(bn)?R(bn).t:null; const lim=Math.min(...[sbT,bnT,innerHeight].filter(x=>x!==null));
  const card=[...document.querySelectorAll('#content .admh2-body [onclick^="memh2Tap"]')].find(vis);
  if(!card) return {lim,sbT,bnT,card:'無今天課卡'};
  const btn=[...card.querySelectorAll('*')].find(e=>vis(e)&&/^✓?\s*簽到$/.test((e.innerText||'').trim())&&(e.tagName==='BUTTON'||e.getAttribute('onclick')||getComputedStyle(e).cursor==='pointer'))||[...card.querySelectorAll('*')].reverse().find(e=>vis(e)&&/簽到/.test(e.innerText||''));
  const cr=R(card); if(!btn) return {lim,sbT,bnT,card:cr,btn:'找不到簽到鈕'};
  const br=R(btn); const pts={中心:[(br.l+br.r)/2,(br.t+br.b)/2],左上:[br.l+3,br.t+3],右上:[br.r-3,br.t+3],左下:[br.l+3,br.b-3],右下:[br.r-3,br.b-3]};
  const hit={}; for(const [k,[x,y]] of Object.entries(pts)){ if(y>=innerHeight){hit[k]='畫面外';continue;} const el=document.elementFromPoint(x,y); hit[k]=!el?'無':(btn===el||btn.contains(el))?'按鈕':(card.contains(el)?'課卡其他處':(sb&&sb.contains(el)?'被自主列蓋住':(bn&&bn.contains(el)?'被底部列蓋住':(el.className||el.tagName).toString().slice(0,20)))); }
  return {lim,sbT,bnT,card:cr,btn:{...br,tag:btn.tagName,cls:String(btn.className).slice(0,30),focusable:btn.tabIndex>=0||btn.tagName==='BUTTON'},全顆可見:br.b<=lim&&br.t>=54,hit}; };
const order=async page=>{ await page.evaluate(()=>{ document.activeElement&&document.activeElement.blur(); window.scrollTo(0,0); const c=document.querySelector('.content'); if(c) c.scrollTop=0; }); const seq=[];
  for(let i=0;i<14;i++){ await page.keyboard.press('Tab'); const d=await page.evaluate(()=>{ const e=document.activeElement; if(!e||e===document.body) return null; const r=e.getBoundingClientRect(); const z=e.closest('#content')?'內容':(e.closest('#mem-selfbar')?'自主列':(e.closest('#bottom-nav')?'底部列':(e.closest('.topbar')?'頂列':'其他'))); return z+'「'+(e.innerText||e.getAttribute('aria-label')||e.className||e.tagName).toString().replace(/\s+/g,'').slice(0,14)+'」y'+Math.round(r.top+(window.scrollY||0)); }); seq.push(d||'—'); }
  return seq; };
const dom=()=>{ const root=document.querySelector('#content .admh2'); if(!root) return []; return [...root.children].filter(e=>e.getClientRects().length).map(e=>{ const r=e.getBoundingClientRect(); return String(e.className).split(' ')[0]+'@y'+Math.round(r.top); }); };
(async()=>{ for(const [fx,fl] of [['g1b-n0','0堂'],['g1b-n1','1堂'],['g1b-n4','4堂']]) for(const [w,h] of [[375,667],[390,844]]) for(const v of ['old','new']){
  const {page,ctx,errs}=await H.open('member',w,{port:V[v][0],height:h,mobile:true,ua:MUA,fixtures:`/home/user/qa/fixtures-${fx}.js`}); await page.waitForTimeout(1800); await page.evaluate(()=>{try{closeModal();}catch(_){}}); await page.waitForTimeout(500);
  const db0=await page.evaluate(()=>JSON.stringify(window.__FAKE_DB));
  const p=await page.evaluate(probe); const d=await page.evaluate(dom);
  await page.screenshot({path:`${OUT}/${fl}-${w}x${h}-首屏__${V[v][1]}.png`});
  const o=await order(page);
  const db1=await page.evaluate(()=>JSON.stringify(window.__FAKE_DB));
  console.log(`== ${fl} ${w}x${h} ${v}\n  量測 ${JSON.stringify(p)}\n  DOM順序(畫面位置) ${d.join(' → ')}\n  Tab順序 ${o.join(' → ')}\n  ${db0===db1?'資料不變':'⚠資料變了'} pe ${errs.filter(e=>e.startsWith('pageerror')).length}`); await ctx.close(); }
 await H.close(); })();
