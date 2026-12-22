const {JSDOM}=require(process.env.JSDOM_PATH||'jsdom');
const fs=require('fs');
const html=fs.readFileSync(process.argv[2],'utf8');
const dom=new JSDOM(html,{runScripts:'dangerously',pretendToBeVisual:true});
setTimeout(()=>{
  const fr=[...dom.window.document.querySelectorAll('iframe')];
  const st=fr.map(f=>{ try{ const d=f.contentDocument; return (d.querySelector('.modal')?'M':'')+(d.getElementById('toast')&&d.getElementById('toast').textContent?'T':''); }catch(e){ return 'X'; } });
  console.log('iframes',fr.length,'withContent',st.filter(Boolean).length, st.join(','));
  process.exit(0);
},2500);
