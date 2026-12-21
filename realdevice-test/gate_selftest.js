// 只在電腦上用 Node 跑：node realdevice-test/gate_selftest.js
// 從 serve-candidate-test.ps1 取出候選頁的 config.js，在模擬的瀏覽器裡證明「送出鎖」：
// 確認前／確認沒過時，連測試庫的寫入（新增、改期、登入等 POST／PATCH／DELETE）一律在瀏覽器裡擋下、不會送到網路；確認通過才放行。
// 不連任何資料庫、不登入、不送出。
'use strict';
const fs = require('fs'), path = require('path'), vm = require('vm');
const ps1 = fs.readFileSync(path.join(__dirname, 'serve-candidate-test.ps1'), 'utf8');
const tpl = ps1.slice(ps1.indexOf("$Config = @'\n") + "$Config = @'\n".length, ps1.indexOf("'@\n$Config = $Config.Replace"));
const HOST = 'kucvxpjatptfckhlxptj.supabase.co', RUN = 'pr7rd-r4-20261221';
const js = tpl.replace('__URL__', 'https://' + HOST).replace('__ANON__', 'anon').replace('__HOST__', HOST).replace('__RUN__', RUN).replace('__VER__', '261221.1722');

function makePage({ marker, clientUrl, origin = 'http://127.0.0.1:8766/' }) {
  const net = [];             // 真的送到網路上的請求
  let markerReply = marker;   // 標記函式回什麼
  const listeners = {};
  const intervals = [];
  const win = {
    location: new URL(origin),
    document: { readyState: 'loading', addEventListener: (e, f) => { (listeners[e] = listeners[e] || []).push(f); },
                createElement: () => ({ style: {} }), body: { appendChild() {} }, write() {} },
    navigator: {},
    fetch: async (u, init) => {
      const url = String(u && u.url || u);
      net.push({ url, method: (init && init.method) || 'GET' });
      if (url.endsWith('/rpc/fn_pr7rd_marker')) {
        if (markerReply === 'neterr') throw new Error('net');
        return { ok: !!markerReply, json: async () => markerReply };
      }
      return { ok: true, json: async () => ({}) };
    },
    WebSocket: function () {}, XMLHttpRequest: undefined,
    setInterval: (f) => { intervals.push(f); }, URL, Promise, Error, String,
  };
  win.window = win;
  vm.createContext(win);
  vm.runInContext(js, win);
  return {
    win, net,
    async loadApp() { // 模擬 index.html 建立 supabase 用戶端，然後 DOMContentLoaded
      vm.runInContext(`var sb = { supabaseUrl: ${JSON.stringify(clientUrl)} };`, win);
      win.document.readyState = 'interactive';
      (listeners.DOMContentLoaded || []).forEach(f => f());
      await new Promise(r => setTimeout(r, 20));
    },
    setMarker(v) { markerReply = v; },
    async tick() { intervals.forEach(f => f()); await new Promise(r => setTimeout(r, 20)); },
    state: () => win.__pr7Gate.state(),
  };
}
const GOOD = { project: 'yugym-sprint3-test', run_id: RUN };
const writeUrl = `https://${HOST}/rest/v1/rpc/fn_book_session`;
async function tryWrite(p, method = 'POST') {
  const before = p.net.length;
  try { await p.win.fetch(writeUrl, { method }); return { sent: p.net.length > before, err: null }; }
  catch (e) { return { sent: p.net.length > before, err: e.message }; }
}
const results = [];
function check(name, cond, detail) { results.push(`${cond ? 'PASS' : 'FAIL'} ${name}${detail ? '：' + detail : ''}`); }

(async () => {
  // 1. 確認前送出：先排隊、不送；確認通過後才送
  {
    const p = makePage({ marker: GOOD, clientUrl: 'https://' + HOST });
    const pending = p.win.fetch(writeUrl, { method: 'POST' });
    await new Promise(r => setTimeout(r, 10));
    check('1a 確認前的送出先排隊、沒有送到網路', !p.net.some(x => x.url === writeUrl), p.state());
    await p.loadApp();
    await pending.catch(() => {});
    check('1b 確認通過（綠條）後才送出', p.state() === 'ok' && p.net.some(x => x.url === writeUrl && x.method === 'POST'));
  }
  // 2. 標記函式回錯的本輪 → 紅條，寫入擋下、讀取放行
  {
    const p = makePage({ marker: { project: 'yugym-sprint3-test', run_id: 'other' }, clientUrl: 'https://' + HOST });
    await p.loadApp();
    for (const m of ['POST', 'PATCH', 'PUT', 'DELETE']) { const r = await tryWrite(p, m); check(`2 本輪不符時 ${m} 被擋`, !r.sent && /PR7_LOCKED/.test(r.err || ''), p.state()); }
    const before = p.net.length; await p.win.fetch(`https://${HOST}/rest/v1/bookings?select=id`);
    check('2 本輪不符時讀取（GET）放行', p.net.length === before + 1);
    const lr = await (async () => { const b = p.net.length; try { await p.win.fetch(`https://${HOST}/auth/v1/token?grant_type=password`, { method: 'POST' }); } catch (e) { return { sent: p.net.length > b, err: e.message }; } return { sent: p.net.length > b }; })();
    check('2 本輪不符時登入也送不出', !lr.sent && /PR7_LOCKED/.test(lr.err || ''));
  }
  // 3. 標記函式連不上 → 紅條，寫入擋下
  {
    const p = makePage({ marker: 'neterr', clientUrl: 'https://' + HOST });
    await p.loadApp();
    const r = await tryWrite(p);
    check('3 確認連線失敗時寫入被擋', p.state() === 'fail' && !r.sent && /PR7_LOCKED/.test(r.err || ''));
  }
  // 4. 頁面用戶端指向別的專案 → 紅條，寫入擋下
  {
    const p = makePage({ marker: GOOD, clientUrl: 'https://rlpiomzplckzqnqrvrwc.supabase.co' });
    await p.loadApp();
    const r = await tryWrite(p);
    check('4 用戶端不是測試專案時寫入被擋', p.state() === 'fail' && !r.sent && /PR7_LOCKED/.test(r.err || ''));
    let blocked = false; try { await p.win.fetch('https://rlpiomzplckzqnqrvrwc.supabase.co/rest/v1/bookings'); } catch (e) { blocked = /PR7_TEST_ONLY/.test(e.message); }
    check('4 連正式庫的請求一律擋下', blocked && !p.net.some(x => x.url.includes('rlpiomzplckzqnqrvrwc')));
  }
  // 5. 綠條後重新確認沒過 → 立刻回到上鎖
  {
    const p = makePage({ marker: GOOD, clientUrl: 'https://' + HOST });
    await p.loadApp();
    const r1 = await tryWrite(p);
    p.setMarker(null); await p.tick();
    const r2 = await tryWrite(p);
    check('5 綠條時可送出，之後重新確認沒過就再上鎖', r1.sent && p.state() === 'fail' && !r2.sent && /PR7_LOCKED/.test(r2.err || ''));
  }
  // 6. 不是從啟動腳本開（file://）→ 停止畫面，寫入擋下
  {
    const p = makePage({ marker: GOOD, clientUrl: 'https://' + HOST, origin: 'file:///C:/x/index.html' });
    const r = await tryWrite(p);
    check('6 用 file:// 開時寫入被擋', p.state() === 'fail' && !r.sent && /PR7_LOCKED/.test(r.err || ''));
  }
  console.log(results.join('\n'));
  const fails = results.filter(x => x.startsWith('FAIL')).length;
  console.log(fails ? `失敗 ${fails} 項` : `全部通過（${results.length} 項）`);
  process.exit(fails ? 1 : 0);
})();
