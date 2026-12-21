// 只在電腦上用 Node 跑：node realdevice-test/gate_selftest.js
// 從 serve-candidate-test.ps1 取出候選頁的 config.js，在模擬的瀏覽器裡證明「送出鎖」：
// 確認中、重新確認中、確認沒過、太久沒確認時，連測試庫的寫入（新增、改期、登入等 POST／PATCH／DELETE）一律當場擋下、不排隊、不會送到網路；
// 轉綠後也不會自動補送；只有確認通過、而且還在 90 秒內才放行。
// 不連任何資料庫、不登入、不送出。
'use strict';
const fs = require('fs'), path = require('path'), vm = require('vm');
const ps1 = fs.readFileSync(path.join(__dirname, 'serve-candidate-test.ps1'), 'utf8');
const tpl = ps1.slice(ps1.indexOf("$Config = @'\n") + "$Config = @'\n".length, ps1.indexOf("'@\n$Config = $Config.Replace"));
const HOST = 'kucvxpjatptfckhlxptj.supabase.co', RUN = 'pr7rd-r4-20261221';
const js = tpl.replace('__URL__', 'https://' + HOST).replace('__ANON__', 'anon').replace('__HOST__', HOST).replace('__RUN__', RUN).replace('__VER__', '261221.1722');

function makePage({ marker, clientUrl, origin = 'http://127.0.0.1:8766/' }) {
  const net = [];             // 真的送到網路上的請求
  let markerReply = marker;   // 標記函式回什麼；'hang' 表示一直沒回應（重新確認中）
  const clock = { now: 1700000000000 };
  const FakeDate = { now: () => clock.now };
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
        if (markerReply === 'hang') return new Promise(() => {});
        return { ok: !!markerReply, json: async () => markerReply };
      }
      return { ok: true, json: async () => ({}) };
    },
    WebSocket: function () {}, XMLHttpRequest: undefined,
    setInterval: (f) => { intervals.push(f); }, URL, Promise, Error, String, Date: FakeDate,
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
    advance(ms) { clock.now += ms; },
    async tick() { intervals.forEach(f => f()); await new Promise(r => setTimeout(r, 20)); },
    state: () => win.__pr7Gate.state(),
    open: () => win.__pr7Gate.open(),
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
  // 1. 確認中送出：當場擋下、不排隊；轉綠後也不會自動補送
  {
    const p = makePage({ marker: GOOD, clientUrl: 'https://' + HOST });
    const r = await tryWrite(p);
    check('1a 確認中的送出當場擋下、沒有送到網路', p.state() === 'pending' && !r.sent && /PR7_LOCKED/.test(r.err || ''));
    await p.loadApp();
    check('1b 轉綠後，確認中被擋的送出沒有自動補送', p.state() === 'ok' && !p.net.some(x => x.url === writeUrl));
    const r2 = await tryWrite(p);
    check('1c 轉綠後由人重新送出才會送', r2.sent && !r2.err);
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
  // 5. 綠條後重新確認：一開始就上鎖，不沿用舊綠條；沒過就維持上鎖
  {
    const p = makePage({ marker: GOOD, clientUrl: 'https://' + HOST });
    await p.loadApp();
    const r1 = await tryWrite(p);
    p.setMarker('hang'); await p.tick();
    const r2 = await tryWrite(p);
    check('5a 重新確認中（還沒回應）就上鎖，不沿用舊綠條', r1.sent && p.state() === 'pending' && !r2.sent && /PR7_LOCKED/.test(r2.err || ''));
    const q = makePage({ marker: GOOD, clientUrl: 'https://' + HOST });
    await q.loadApp();
    q.setMarker(null); await q.tick();
    const r3 = await tryWrite(q);
    check('5b 重新確認沒過就維持上鎖', q.state() === 'fail' && !r3.sent && /PR7_LOCKED/.test(r3.err || ''));
    q.setMarker(GOOD); await q.tick();
    check('5c 之後重新確認通過，先前被擋的送出也沒有自動補送', q.state() === 'ok' && q.net.filter(x => x.url === writeUrl).length === 0);
  }
  // 7. 綠條太久沒重新確認（例如分頁在背景、計時器被暫停）→ 視為上鎖
  {
    const p = makePage({ marker: GOOD, clientUrl: 'https://' + HOST });
    await p.loadApp();
    p.advance(91000);
    const r = await tryWrite(p);
    check('7 上次確認超過 90 秒就擋下送出', p.state() === 'ok' && !p.open() && !r.sent && /PR7_LOCKED/.test(r.err || ''));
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
