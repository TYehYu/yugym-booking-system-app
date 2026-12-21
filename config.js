// PR #7 真機點驗候選包（claude/venue-whole-hour-rc）：這個 config.js 刻意不連任何資料庫。
// 正式站的連線設定已從這個候選包拿掉；直接雙擊 index.html 只會看到下面的停止畫面。
// 點驗請照 realdevice-test/README.md，用 serve-candidate-test.ps1 開，它會另外產生只連測試專案的設定。
window.YUGYM_CONFIG = null;
document.write('<div style="position:fixed;inset:0;z-index:2147483647;background:#b5372e;color:#fff;font:600 18px/1.6 sans-serif;padding:32px">'
  + 'PR #7 點驗候選包：這裡不連任何資料庫，不能直接開 index.html。<br>請照 realdevice-test/README.md，用 serve-candidate-test.ps1 開啟。</div>');
try { window.stop(); } catch (e) {}
