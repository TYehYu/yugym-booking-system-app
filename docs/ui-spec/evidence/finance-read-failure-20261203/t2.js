/* 抽出隔離 checkout 的「真正」函式與其依賴（惰性按名稱載入真實定義）；
   未知符號一律丟 ReferenceError（不再回傳空函式掩蓋漏載）。只替換：DOM、dbGetAll／dbPeek、TODAY／CUR_PAGE／_finTab。 */
const fs=require('fs'),vm=require('vm'),cp=require('child_process');
const REPO='/private/tmp/yugym-mobile-detail-release-20261203';
const NEWS=process.env.MUT?fs.readFileSync(process.env.MUT,'utf8'):fs.readFileSync(REPO+'/index.html','utf8');
const OLD=cp.execSync('git -C '+REPO+' show f293b95ac4df7420aad90f14d14b9cd22d575064:index.html',{maxBuffer:1e9}).toString();
const BUILTIN=['Boolean','parseInt','parseFloat','isNaN','isFinite','Set','Map','WeakMap','RegExp','Error','TypeError','Symbol','encodeURIComponent','decodeURIComponent','Intl','Promise','Date','Math','Object','Array','String','Number','JSON','console','setTimeout','clearTimeout','undefined','NaN','Infinity'];
function defFor(src,name){
  const esc=name.replace(/\$/g,'\\$');
  const re=new RegExp('^(?:async\\s+function\\s+'+esc+'\\s*\\(|function\\s+'+esc+'\\s*\\(|(?:const|let|var)\\s+'+esc+'\\s*=)','m');
  const m=re.exec(src);if(!m)return null;
  const lines=src.slice(m.index).split('\n');let acc='';
  for(let i=0;i<Math.min(lines.length,400);i++){acc+=(i?'\n':'')+lines[i];try{new vm.Script(acc);return acc;}catch(e){}}
  return null;
}
function mk(src,cfg){
  const els={};const mkEl=id=>{const e={id,innerHTML:'',
    insertAdjacentHTML(pos,h){this.innerHTML=pos==='afterbegin'?h+this.innerHTML:this.innerHTML+h;},
    querySelector(sel){const id=sel.replace(/^#/,'');if(this.innerHTML.includes('id="'+id+'"'))return {remove:()=>{this.innerHTML=this.innerHTML.replace(new RegExp('<div[^>]*id="'+id+'"[\\s\\S]*?</button></div>'),'');}};return null;}};return e;};
  const find=id=>{if(els[id])return els[id];for(const e of Object.values(els)){if(e.innerHTML.includes('id="'+id+'"'))return {id,remove:()=>{e.innerHTML=e.innerHTML.replace(new RegExp('<div[^>]*id="'+id+'"[\\s\\S]*?</button></div>'),'');},innerHTML:'',_in:e};}return null;};
  const doc={getElementById:find,body:{}};
  const calls=[];const loaded=[];
  const base={document:doc,window:{},TODAY:new Date('2026-12-03T09:00:00'),CUR_PAGE:cfg.page||'finance',_finTab:cfg.tab||'matrix',
    dbPeek:t=>cfg.peek?cfg.peek(t):null,
    dbGetAll:async t=>{calls.push(t);const r=cfg.get(t);if(r instanceof Promise)return r;if(r&&r.__fail)throw new Error('read fail '+t);return r||[];}};
  BUILTIN.forEach(k=>{if(!(k in base)&&typeof globalThis[k]!=='undefined')base[k]=globalThis[k];});
  let ctx;
  const proxy=new Proxy(base,{
    has:(t,k)=>typeof k==='string'&&!BUILTIN.includes(k)?true:k in t,
    get:(t,k)=>{ if(typeof k!=='string'||k in t) return t[k];
      const d=defFor(src,k); if(!d) throw new ReferenceError('未載入的依賴（請明確提供或確認來源有定義）：'+k);
      loaded.push(k); vm.runInContext(d.replace(/^(const|let|var)\s/,'var ').replace(/^(async\s+)?function\s+(\w+)/,(m)=>m),ctx);
      const v=ctx[k]; if(!(k in t)) t[k]=v; return t[k]; },
    set:(t,k,v)=>{t[k]=v;return true;}});
  ctx=vm.createContext(proxy);
  return {ctx,els,mkEl,calls,base,loaded,load:names=>names.forEach(n=>proxy[n])};
}
module.exports={mk,NEWS,OLD,REPO};
