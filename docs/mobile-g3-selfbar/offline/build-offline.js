/* G3 會員自主訓練摘要列離線點驗包（2026-12-24，沿用返回鍵點驗包與 PR #9 離線對照頁的做法）。
   用法：node docs/mobile-g3-selfbar/offline/build-offline.js <index.html 路徑> <輸出檔名>
   例：正式版 git show 1d9e0f8:index.html > /tmp/old.html 後
       node build-offline.js /tmp/old.html yugym-g3-old-1901.html；候選版直接用 repo 根目錄 index.html
   ・index.html 的 supabase-js 換成內嵌的 fake-supabase.js（全部虛構資料，不連任何資料庫、沒有登入）
   ・config.js 換成沒有資料庫的內嵌設定；外部字型、QR 碼套件、LINE SDK 拿掉
   ・頁首加 CSP：只准執行頁內程式，連線（connect-src）、外部程式、字型一律 'none'
   每一個要換的字串都要剛好出現一次，對不上就停。 */
const fs=require('fs'), path=require('path');
const src=process.argv[2]||path.join(__dirname,'..','..','..','index.html');
let h=fs.readFileSync(src,'utf8');
const fake=fs.readFileSync(path.join(__dirname,'fake-supabase.js'),'utf8');
const once=(from,to)=>{ const n=h.split(from).length-1; if(n!==1) throw new Error('應該剛好一次，實際 '+n+' 次：'+from.slice(0,80)); h=h.replace(from,()=>to); };
once('<script src="https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2"></script>','<script>/* 假資料層（內嵌） */\n'+fake.replace(/<\/script/gi,'<\\/script')+'\n</script>');
once('<script src="./config.js"></script>',"<script>window.YUGYM_CONFIG={url:'https://fake.invalid',anonKey:'fake',lineLiffId:'',lineLoginChannelId:''};</script>");
[ '<link rel="preconnect" href="https://fonts.googleapis.com">',
  '<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>',
  '<link href="https://fonts.googleapis.com/css2?family=Cormorant+Garamond:wght@400;500;600&family=Inter:wght@400;500;600;700&family=Noto+Sans+TC:wght@300;400;500;700;900&family=Noto+Serif+TC:wght@400;500;600&display=swap" rel="stylesheet">',
  '<script src="https://cdn.jsdelivr.net/npm/qrcodejs@1.0.0/qrcode.min.js"></script>',
  '<script src="https://static.line-scdn.net/liff/edge/2/sdk.js"></script>',
  '<link rel="manifest" href="manifest.json">',
  '<link rel="apple-touch-icon" href="icon-192.png">' ].forEach(s=>once(s,'<!-- 離線對照頁：拿掉外部載入 -->'));
once('@import url("https://font.emtech.cc/css/GenSenRoundedTW");','/* 離線對照頁：拿掉外部字型 */');
const csp="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data: blob:; media-src blob:; connect-src 'none'; font-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'";
const hi=h.indexOf('<head>'); if(hi<0) throw new Error('找不到 <head>');
h=h.slice(0,hi+6)+'\n<meta http-equiv="Content-Security-Policy" content="'+csp+'">\n<!-- G3 會員自主訓練離線點驗頁：完全假資料、沒有登入、不連任何資料庫或網址。勿用在正式站。 -->'+h.slice(hi+6);
const head=h.slice(0,h.indexOf('<body'));
if(/<(script|link)[^>]+(src|href)="https?:\/\//i.test(head)||/@import\s+url\("https?:/i.test(head)) throw new Error('頁首還有對外載入，停止');
if(/supabase-js@/.test(h)) throw new Error('還有 supabase-js，停止');
const ver=(h.match(/^const APP_VERSION = '([^']+)'/m)||[])[1]; if(!/^\d{6}\.\d{4}$/.test(ver||'')) throw new Error('讀不到版號');
const out=path.join(__dirname,process.argv[3]||'yugym-g3-offline.html'); fs.writeFileSync(out,h);
console.log('ok', path.basename(out), 'v'+ver, Math.round(fs.statSync(out).size/1024)+' KB');
