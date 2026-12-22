window.__DB={}; window.__toast=''; window.__sbmode={};
function parseYmd(s){ const p=String(s).split('-'); return new Date(+p[0],+p[1]-1,+p[2]); }
function scGrpKind(x){ return (Array.isArray(x.member_ids)?x.member_ids.length:0)+' 位'; }
var COACHES=[{id:'A',name:'Mango',status:'active'},{id:'B',name:'小曾',status:'active'},{id:'C',name:'Barry',status:'active'},{id:'D',name:'Rocky',status:'active'}];
function coachDisp(c){ return c&&c.name||''; }
async function dbGet(s,id){ if(__sbmode.readFail&&__sbmode.readFail.has(id)) throw new Error('offline'); var r=__DB[id]; return r?JSON.parse(JSON.stringify(r)):null; }
async function dbGetAll(s){ if(s==='coaches') return COACHES; return Object.values(__DB).map(function(r){return JSON.parse(JSON.stringify(r));}); }
async function dbPut(s,o){ if(__sbmode.putFail&&__sbmode.putFail.has(o.id)) throw new Error('Failed to fetch'); __DB[o.id]=JSON.parse(JSON.stringify(o)); }
function tbl(t){return t;}
var sb={ from:function(){ var st={f:[],p:null,u:false}; var b={
  select:function(){ if(st.u) return {maybeSingle:async function(){ var id=st.f.find(function(f){return f[1]==='id';})[2];
      if(__sbmode.netFail&&__sbmode.netFail.has(id)) return {data:null,error:{message:'TypeError: Failed to fetch'},status:0};
      var r=__DB[id]; var okc=st.f.every(function(x){ return x[0]==='is'?(r[x[1]]==null):(String(r[x[1]])===String(x[2])); });
      if(!okc) return {data:null,error:null,status:200};
      Object.assign(r,st.p); return {data:JSON.parse(JSON.stringify(r)),error:null,status:200}; }};
    return b; },
  update:function(p){ st.u=true; st.p=p; return b; }, eq:function(k,v){ st.f.push(['eq',k,v]); return b; }, is:function(k,v){ st.f.push(['is',k,v]); return b; },
  then:function(res,rej){ if(__sbmode.dayFail) return Promise.resolve({data:null,error:{message:'Failed to fetch'},status:0}).then(res,rej);
    var d=(st.f.find(function(f){return f[1]==='date';})||[])[2]; return Promise.resolve({data:Object.values(__DB).filter(function(r){return r.date===d;}),error:null,status:200}).then(res,rej); } };
  return b; } };
function showModal(html){ document.querySelectorAll('.modal-bg').forEach(function(e){e.remove();}); var bg=document.createElement('div'); bg.className='modal-bg'; bg.id='modal-bg'; bg.innerHTML='<div class="modal">'+html+'</div>'; document.body.appendChild(bg); }
function closeModal(){ var m=document.getElementById('modal-bg'); if(m) m.remove(); }
function showToast(m){ window.__toast=m; var t=document.getElementById('toast'); t.textContent=m; t.classList.add('show'); }
function uiBusy(){ return function(){}; } async function onceAct(k,f){ return f(); } function navTo(){} var CUR_PAGE='x';
function dbCacheClear(){} function dbCacheApply(){} function mchgNotify(){} function isDeskLike(){return true;} function bkCanSub(){return true;}
function collapseBkCard(){} function cxSafeFocus(){} function ashEditAsk(){} function dbFriendlyError(e){ return new Error(String(e&&e.message||e)); }
async function grpSeriesLater(b){ var all=Object.values(__DB).filter(function(x){return x.id!==b.id&&x.recurring&&x.category===b.category&&x.coach_id===b.coach_id&&x.start_time===b.start_time&&x.date>b.date;}).sort(function(a,c){return a.date<c.date?-1:1;});
  return {series:all.map(function(x){return JSON.parse(JSON.stringify(x));}), solo:[]}; }
