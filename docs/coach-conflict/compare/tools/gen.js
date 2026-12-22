// 產生不連資料庫的新舊畫面對照頁＋用 jsdom 實跑同一組情境記下結果。
// node gen.js <out_dir> <old index.html> <new index.html> <old label> <new label>
const fs=require('fs'), path=require('path');
const {JSDOM}=require(process.env.JSDOM_PATH||'jsdom');
const [OUT,OLDF,NEWF,OLDL,NEWL]=process.argv.slice(2);
const SRC={old:fs.readFileSync(OLDF,'utf8'), new:fs.readFileSync(NEWF,'utf8')};
function fnSrc(src,name){
  const re=new RegExp('(^|\\n)(async )?function '+name.replace(/\$/g,'\\$')+'\\(');
  const m=re.exec(src); if(!m) return '';
  const i=m.index+(m[1]?1:0);
  const e=src.indexOf('\n}',i);            // 這個檔的函式都以行首的 } 結束（單行函式例外）
  const nl=src.indexOf('\n',i);
  if(/\}\s*$/.test(src.slice(i,nl)) && (src.slice(i,nl).split('{').length===src.slice(i,nl).split('}').length)) return src.slice(i,nl);
  return src.slice(i,e+2);
}
const NAMES=['escH','bkCoachId','timeToMin','bkHoldExpired','scSeriesRows','scSeriesList','scAllBtn','grpCoachPick','grpCoachSet','grpCoachRunLater','grpCoachRun','_grpCoachRun',
  'grpCoachScopeKey','grpCoachNextSub','grpCoachOne','grpCoachUnknown','coachSlotClash','coachDayRows','coachCondUpdate','coachWriteMsg','bkOrbitSubSet'];
const LIB={}; for(const v of ['old','new']) LIB[v]='const SC_SHOW=3;\n'+NAMES.map(n=>fnSrc(SRC[v],n)).filter(Boolean).join('\n');
const CSS=(()=>{ const s=SRC.new; const h=s.slice(0,s.search(/\n<body[ >]/)); let out=''; h.replace(/<style[^>]*>([\s\S]*?)<\/style>/g,(m,c)=>{out+=c+'\n';}); return out; })();
const ENV=fs.readFileSync(path.join(__dirname,'env.js'),'utf8');
const SC=require(path.join(__dirname,'scenarios.js'));

async function runJsdom(v,s){
  const dom=new JSDOM('<!doctype html><html><body><div id="toast"></div></body></html>',{runScripts:'outside-only'});
  const w=dom.window;
  w.eval(ENV); w.eval(LIB[v]);
  w.__DB=JSON.parse(JSON.stringify(Object.fromEntries(s.db.map(r=>[r.id,r]))));
  w.__sbmode={dayFail:!!(s.mode&&s.mode.dayFail), netFail:new w.Set((s.mode&&s.mode.netFail)||[]), putFail:new w.Set((s.mode&&s.mode.putFail)||[])};
  let err='';
  try{ await w.eval('(async()=>{'+s.run+'})()'); }catch(e){ err=String(e&&e.message||e).split('\n')[0]; }
  const m=w.document.querySelector('.modal');
  const text=t=>String(t||'').replace(/\s+/g,' ').trim();
  const btns=m?[...m.querySelectorAll('button.ash-eirow')].map(b=>({name:text(b.querySelector('.ash-eilb')&&b.querySelector('.ash-eilb').textContent), clickable:!!b.getAttribute('onclick'), note:text([...b.querySelectorAll('.ash-eisub')].map(x=>x.textContent).join(' '))})):[];
  const coaches=Object.values(w.__DB).filter(r=>r.category==='小班肌力').sort((a,b)=>a.date<b.date?-1:1).map(r=>r.date.slice(5)+' '+r.coach_id+(r.substitute_coach_id?('（代課 '+r.substitute_coach_id+'）'):''));
  return {toast:w.__toast||'', modal:m?text(m.textContent).slice(0,600):'', buttons:btns, after:coaches, err};
}
(async()=>{
  const res=[];
  for(const s of SC) for(const v of ['old','new']) res.push(Object.assign({k:s.k,v},await runJsdom(v,s)));
  fs.writeFileSync(path.join(OUT,'results.json'),JSON.stringify({old:OLDL,new:NEWL,results:res},null,1));
  const page=`<!doctype html><html lang="zh-Hant"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>PR #10 新舊畫面對照（不連資料庫）</title>
<style>
body{font-family:-apple-system,"Noto Sans TC",sans-serif;background:#F4F0E8;color:#1f2a24;margin:0;padding:18px;}
h1{font-size:20px;margin:0 0 4px;} .sub{font-size:13px;color:#5b6660;margin-bottom:16px;line-height:1.7}
.sc{background:#fff;border:1px solid #e2dccf;border-radius:12px;padding:14px;margin:0 0 18px;}
.sc h2{font-size:15px;margin:0 0 4px;} .sc p{font-size:12.5px;color:#5b6660;margin:0 0 10px;line-height:1.7}
.row{display:flex;gap:14px;flex-wrap:wrap;align-items:flex-start}
.col{flex:1 1 300px;min-width:300px} .col h3{font-size:13px;margin:0 0 6px;} .col h3 .tag{font-size:11px;padding:2px 8px;border-radius:99px;background:#eee;margin-left:6px}
.old h3 .tag{background:#f3e3d3} .new h3 .tag{background:#dfe9dc}
.frames{display:flex;gap:8px;align-items:flex-start;overflow-x:auto}
.fw{border:1px solid #ddd;border-radius:8px;overflow:hidden;background:#fafafa;flex:none}
.fw .lb{font-size:11px;color:#777;padding:3px 6px;border-bottom:1px solid #eee;background:#fff}
.fw .box{overflow:hidden} .fw iframe{border:0;transform-origin:0 0;display:block}
.out{font-size:12px;background:#f8f6f1;border-radius:8px;padding:8px 10px;margin-top:8px;line-height:1.7;white-space:pre-wrap}
</style></head><body>
<h1>PR #10 團課換教練：新舊畫面對照</h1>
<div class="sub">左＝舊版 ${OLDL}，右＝候選 ${NEWL}。畫面是從兩版 index.html 抽出<b>真正的函式與 CSS</b>，在假資料裡跑出來的，<b>不連任何資料庫</b>。每個情境有桌機寬（1280，縮小顯示）和手機寬（390）。下面灰底文字是同一份程式在 jsdom 跑出的結果，也存在 results.json。</div>
<script type="text/plain" id="appcss">${CSS.replace(/<\/script/gi,'<\\/script')}</script>
<script>
const LIB=${JSON.stringify(LIB).replace(/<\/script/gi,'<\\/script')};
const ENV=${JSON.stringify(ENV).replace(/<\/script/gi,'<\\/script')};
const SC=${JSON.stringify(SC)};
const RES=${JSON.stringify(res)};
</script>
<div id="list"></div>
<script>
const css=document.getElementById('appcss').textContent;
const list=document.getElementById('list');
function frame(v,s,w,h,scale){
  const wrap=document.createElement('div'); wrap.className='fw';
  wrap.innerHTML='<div class="lb">'+(w>500?'桌機 1280':'手機 390')+'</div><div class="box" style="width:'+Math.round(w*scale)+'px;height:'+Math.round(h*scale)+'px"></div>';
  const f=document.createElement('iframe'); f.width=w; f.height=h; f.style.width=w+'px'; f.style.height=h+'px'; f.style.transform='scale('+scale+')';
  wrap.querySelector('.box').appendChild(f);
  setTimeout(()=>{
    const d=f.contentDocument; d.open(); d.write('<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"><style>'+css+'</style></head><body><div id="toast"></div></body></html>'); d.close();
    const w2=f.contentWindow;
    w2.eval(ENV); w2.eval(LIB[v]);
    w2.__DB=JSON.parse(JSON.stringify(Object.fromEntries(s.db.map(r=>[r.id,r]))));
    w2.__sbmode={dayFail:!!(s.mode&&s.mode.dayFail), netFail:new w2.Set((s.mode&&s.mode.netFail)||[]), putFail:new w2.Set((s.mode&&s.mode.putFail)||[])};
    w2.eval('(async()=>{'+s.run+'})()').catch(e=>console.error(e));
  },0);
  return wrap;
}
SC.forEach(s=>{
  const el=document.createElement('div'); el.className='sc';
  el.innerHTML='<h2>'+s.t+'</h2><p>'+s.d+'</p><div class="row"></div>';
  ['old','new'].forEach(v=>{
    const c=document.createElement('div'); c.className='col '+v;
    c.innerHTML='<h3>'+(v==='old'?'舊版':'候選')+'<span class="tag">'+(v==='old'?'${OLDL}':'${NEWL}')+'</span></h3><div class="frames"></div>';
    const fr=c.querySelector('.frames'); fr.appendChild(frame(v,s,1280,820,0.3)); fr.appendChild(frame(v,s,390,700,0.62));
    const r=RES.find(x=>x.k===s.k&&x.v===v);
    const o=document.createElement('div'); o.className='out';
    o.textContent=(r.toast?('提示：'+r.toast+'\\n'):'')+(r.buttons.length?('選項：'+r.buttons.map(b=>b.name+(b.clickable?'（可點）':'（不能點）')+(b.note?(' '+b.note):'')).join('、')+'\\n'):'')+'跑完的課：'+r.after.join('｜')+(r.err?('\\n程式錯誤：'+r.err+'（畫面沒有提示）'):'');
    c.appendChild(o); el.querySelector('.row').appendChild(c);
  });
  list.appendChild(el);
});
</script></body></html>`;
  fs.writeFileSync(path.join(OUT,'index.html'),page);
  for(const r of res) console.log(r.k,r.v,'|',r.toast||'(modal)','|',r.buttons.map(b=>b.name+(b.clickable?'+':'-')).join(','),'|',r.after.join(' '),'|',r.modal.slice(0,160),r.err);
})();
