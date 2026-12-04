const fs=require('fs'),path=require('path'),crypto=require('crypto');
const {extract}=require('./harness');
const repo=path.resolve(__dirname,'../../..'),src=fs.readFileSync(path.join(repo,'index.html'),'utf8');
const out=process.argv[2];if(!out)throw Error('Pass an output directory');
const css=src.slice(src.indexOf('<style>')+7,src.indexOf('</style>'));
const version=src.match(/const APP_VERSION = '([^']+)'/)[1];
const safe=s=>s.replace(/<\/script/gi,'<\\/script');
const js=fs.readFileSync(path.join(__dirname,'harness.js'),'utf8')+'\nlet _toastTimer=null;\n'+extract(src,'showToast')+'\n'+extract(src,'cxBusy');
const fn=JSON.stringify(extract(src,'_doSaleUndo'));
const html=`<!doctype html><html lang="zh-Hant"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline' 'unsafe-eval'; style-src 'unsafe-inline'; connect-src 'none'; img-src data:">
<title>舊票撤銷隔離驗收 ${version}</title><style>${css}
body{display:block;padding:16px;height:auto;overflow:auto}.fixture{max-width:640px;margin:0 auto;background:white;padding:16px;border-radius:16px}.fixture h1{font-size:22px}.fixture select{width:100%;font-size:16px;min-height:44px}.fixture p{margin:12px 0}.fixture button{min-height:44px}.fixture pre{white-space:pre-wrap;overflow-wrap:anywhere;font-size:14px}#modal-bg{position:relative;display:block;background:none;padding:0}#modal-bg .modal{width:100%;max-width:none;max-height:none;margin:12px 0}.fixture .modal-body{padding:16px}#toast{overflow-wrap:anywhere}
</style><body><main class="fixture"><h1>舊票撤銷隔離驗收 ${version}</h1><p>全部為合成資料；不連資料庫、不發網路請求。這不是產品新增畫面。</p>
<label for="scenario">測試情境</label><select id="scenario"><option value="first">第一筆收款刪除失敗</option><option value="second">第二筆收款刪除失敗</option><option value="read">合約讀取失敗</option><option value="invoice">發票處理失敗</option><option value="normal">正常控制組</option></select>
<div id="modal-bg"><section class="modal" role="dialog" aria-label="合成舊票退回"><div class="modal-body"><p>合成會員・舊票 6 堂・兩筆收款各 $500</p><p>只有本頁記憶體會改變，沒有真實會員或交易。</p></div><div class="modal-foot"><button type="button" class="btn btn-ghost" onclick="resetCase()">重設合成資料</button><button type="button" class="btn btn-danger" onclick="runCase()">模擬退回</button></div></section></div>
<pre id="result">尚未執行</pre></main><div id="toast" class="toast" role="alert"></div>
<script>${safe(js)}
const FIXTURE_SOURCE=${safe(fn)};
function resetCase(){document.getElementById('modal-bg').style.display='block';document.getElementById('result').textContent='已重設合成資料';}
async function runCase(){
 const choice=document.getElementById('scenario').value;
 const cfg={first:{failAt:'delete:purchases:SYN-P1'},second:{failAt:'delete:purchases:SYN-P2'},read:{failAt:'readAll:contracts'},invoice:{failAt:'invoice:SYN-P1'},normal:{}}[choice];
 const fixture=UndoFixture.createScenario(FIXTURE_SOURCE,cfg,{toast:showToast,busy:()=>{fixtureDone=cxBusy('退回中…');},done:()=>fixtureDone(),close:()=>{document.getElementById('modal-bg').style.display='none';}});
 let fixtureDone=()=>{};await fixture.run();const s=fixture.state;
 document.getElementById('result').textContent=JSON.stringify({情境:choice,原票收款筆數:s.purchases.filter(p=>p.ticket_id===s.id).length,票券狀態:s.ticket.status,訊息:s.toasts,網路與資料庫連線:0},null,2);
}
</script></body></html>`;
fs.mkdirSync(out,{recursive:true});fs.writeFileSync(path.join(out,'index.html'),html);
console.log(JSON.stringify({version,source_sha256:crypto.createHash('sha256').update(src).digest('hex'),file:path.join(out,'index.html'),network:'CSP connect-src none'}));
