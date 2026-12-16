/* D06-R02-B：簡易課卡面板 —— 靜態守門（開卡序號、面板樣式、不改共用 modal） */
const fs=require('fs'), path=require('path');
const s=fs.readFileSync(path.join(__dirname,'..','index.html'),'utf8');
let pass=0, fail=0;
const ok=(n,c)=>{ if(c)pass++; else{fail++; console.log('✗ '+n);} };
const fn=name=>{ const a=s.indexOf('async function '+name+'('); return a<0?'':s.slice(a,s.indexOf('\n}\n',a)); };
ok('收卡跳號', /function collapseBkCard\(\)\{\n  window\._bkpSeq\+\+;/.test(s));
ok('openCourseCard 讀完先比對序號', /_seq=\+\+window\._bkpSeq;[\s\S]{0,80}await dbGet[\s\S]{0,60}_seq!==window\._bkpSeq/.test(fn('openCourseCard')));
ok('expandBkCard 兩條開卡路徑都帶序號', /seq:_seq, pending:true/.test(fn('expandBkCard')) && /acts\.seq=_seq/.test(fn('expandBkCard')));
const pop=fn('bkCardPop');
ok('掛上畫面前再比對一次', pop.indexOf('_seq!==window._bkpSeq) return;   /* D06-R02-B：等資料')>0 && pop.indexOf('_seq!==window._bkpSeq) return;   /* D06-R02-B：等資料')<pop.indexOf('document.body.appendChild(host)'));
ok('只有員工卡變面板', /_panel=_admSheet \?/.test(pop));
ok('面板不沿用桌機錨點定位', /if\(!_panel && !isMobileLayout\(\) && _elOk\)/.test(pop));
ok('面板透明底不模糊', /\.bkp-panel \.mtp-back\{background:transparent;backdrop-filter:none/.test(s));
ok('桌機寬度同 modal-side', /\.bkp-side \.mtp\{left:auto;width:min\(560px,94vw\)/.test(s));
const sm=s.slice(s.indexOf('function showModal(html){'), s.indexOf('function closeModal()'));
ok('showModal 未改', sm.length>0 && !/bkp/.test(sm));
console.log(`bkpanel：${pass} 過／${fail} 敗`); process.exit(fail?1:0);
