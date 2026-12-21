# PR #7 真機點驗用候選版（只連測試專案 yugym-sprint3-test，絕不連正式庫）。
# 這個分支（claude/venue-whole-hour-rc）只給點驗，不要合併、不要推到 master。
#
# 桌機點驗（預設只開本機 127.0.0.1，同網路的其他裝置連不到）：
#   powershell -ExecutionPolicy Bypass -File .\serve-candidate-test.ps1
#   → 桌機開 http://127.0.0.1:8766/
# 手機點驗（只開你指定的那一個私人網路 IP；不指定就不開給手機）：
#   powershell -ExecutionPolicy Bypass -File .\serve-candidate-test.ps1 -PhoneIP 192.168.1.23
#   → 桌機和手機都開 http://192.168.1.23:8766/ （這時 127.0.0.1 不開）
#   IP 必須是這台電腦自己的、屬於 10.x / 172.16–31.x / 192.168.x 私人網段，否則腳本會停。
# 只送出白名單裡的檔案（index.html、config.js、sw.js、manifest.json、兩個 icon、img 資料夾裡的圖片），其他一律 404。
# 瀏覽器只准連測試專案（伺服器送 Content-Security-Policy 的 connect-src），連正式庫的請求會被瀏覽器擋下。
# 畫面底部的條：紅色＝還沒確認；綠色＝已用只存在測試庫的函式確認連到本輪測試庫。
# 不是綠色時（包含每分鐘重新確認的那一下），系統本身會當場擋下所有送出（新增、改期、取消、登入都送不出去），不排隊、轉綠後也不會自動補送，不靠人看紅條停手。
param([string]$PhoneIP = "")
$ErrorActionPreference = "Stop"
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$Repo = Split-Path -Parent $Here
$Port = 8766
$TestHost = "kucvxpjatptfckhlxptj.supabase.co"
$TestUrl = "https://$TestHost"
$TestAnon = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Imt1Y3Z4cGphdHB0ZmNraGx4cHRqIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODQxODQ4MDEsImV4cCI6MjA5OTc2MDgwMX0.T6ztLSdX0rRXKMzg9LYgL3emjLqtGjb1ey5Mjjl05BU"
$RunId = "pr7rd-r4-20261221"

# 1. 決定要開哪個介面
$Bind = [System.Net.IPAddress]::Loopback
$HostOk = @("127.0.0.1:$Port", "localhost:$Port")
if ($PhoneIP -ne "") {
  $Ip = $null
  if (-not [System.Net.IPAddress]::TryParse($PhoneIP, [ref]$Ip) -or $Ip.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) { throw "PhoneIP 不是 IPv4：$PhoneIP" }
  $B = $Ip.GetAddressBytes()
  $Private = ($B[0] -eq 10) -or ($B[0] -eq 172 -and $B[1] -ge 16 -and $B[1] -le 31) -or ($B[0] -eq 192 -and $B[1] -eq 168)
  if (-not $Private) { throw "PhoneIP 不是私人網路位址（10.x、172.16–31.x、192.168.x）：$PhoneIP" }
  $Mine = @(Get-NetIPAddress -AddressFamily IPv4 | ForEach-Object { $_.IPAddress })
  if ($Mine -notcontains $PhoneIP) { throw "這台電腦沒有 $PhoneIP 這個位址。這台電腦的位址：$($Mine -join ', ')" }
  $Bind = $Ip
  $HostOk = @("${PhoneIP}:$Port")
}

# 2. 在暫存資料夾組出網站：只複製需要的檔案；config.js 換成只連測試專案；sw.js 是空的（不做離線快取）
$Site = Join-Path $env:TEMP "yugym-pr7-candidate"
if (Test-Path $Site) { Remove-Item -Recurse -Force $Site }
New-Item -ItemType Directory -Path $Site | Out-Null
foreach ($f in @("index.html","manifest.json","icon-192.png","icon-512.png")) { Copy-Item (Join-Path $Repo $f) $Site }
if (Test-Path (Join-Path $Repo "img")) { Copy-Item -Recurse (Join-Path $Repo "img") (Join-Path $Site "img") }
Set-Content -Path (Join-Path $Site "sw.js") -Value "" -Encoding UTF8
$Ver = (Select-String -Path (Join-Path $Site "index.html") -Pattern "^const APP_VERSION = '([^']+)'" | Select-Object -First 1).Matches[0].Groups[1].Value
if ($Ver -notmatch '^\d{6}\.\d{4}$') { throw "讀不到版號" }
$Config = @'
window.YUGYM_CONFIG = { url: '__URL__', anonKey: '__ANON__', lineLiffId: '', lineLoginChannelId: '' };
(function () {
  var TEST_HOST = '__HOST__', RUN = '__RUN__', VER = '__VER__';
  // 送出鎖：state 是 pending（確認中）、ok（已確認連到本輪測試庫）、fail（確認沒過）。
  // 只有「state 是 ok、而且上次確認通過還不到 90 秒」才放行寫入（POST／PATCH／PUT／DELETE，包含登入）。
  // 其他時候（確認中、重新確認中、確認沒過、太久沒確認）寫入一律當場擋下、不排隊、不送到網路上；之後轉綠也不會自動補送，要人重新按。
  // 讀取（GET／HEAD）只連得到測試庫，照常放行。每次重新確認一開始就先回到上鎖，不沿用舊綠條。
  var state = 'pending', okAt = 0, seq = 0, clientHost = '', bar = null;
  var FRESH_MS = 90000;
  var seen = { test: 0, blocked: 0, locked: 0, other: 0 };
  function hostOf(u) { try { return new URL(String(u && u.url || u), location.href).host; } catch (e) { return ''; } }
  function methodOf(input, init) { return String((init && init.method) || (input && typeof input === 'object' && input.method) || 'GET').toUpperCase(); }
  function isRead(m) { return m === 'GET' || m === 'HEAD' || m === 'OPTIONS'; }
  function otherSupabase(h) { return h !== TEST_HOST && (/supabase\.(co|in)$/.test(h) || h.indexOf('rlpiomzplckzqnqrvrwc') >= 0); }
  function isOpen() { return state === 'ok' && (Date.now() - okAt) < FRESH_MS; }
  function lockedError() { seen.locked++; paint(); return new Error('PR7_LOCKED: 還沒確認連到本輪測試庫，系統已擋下這次送出（不會自動補送）'); }
  var realFetch = window.fetch.bind(window);
  window.fetch = function (input, init) {
    var h = hostOf(input);
    if (otherSupabase(h)) { seen.blocked++; paint(); return Promise.reject(new Error('PR7_TEST_ONLY: 擋下非測試專案的連線 ' + h)); }
    if (h !== TEST_HOST) { seen.other++; return realFetch(input, init); }
    if (!isRead(methodOf(input, init)) && !isOpen()) return Promise.reject(lockedError());
    seen.test++;
    return realFetch(input, init);
  };
  var RealXHR = window.XMLHttpRequest;
  if (RealXHR) {
    var xOpen = RealXHR.prototype.open, xSend = RealXHR.prototype.send;
    RealXHR.prototype.open = function (m, u) { this.__pr7 = { m: String(m || 'GET').toUpperCase(), h: hostOf(u) }; return xOpen.apply(this, arguments); };
    RealXHR.prototype.send = function () {
      var t = this.__pr7 || { m: 'GET', h: '' };
      if (otherSupabase(t.h)) { seen.blocked++; paint(); throw new Error('PR7_TEST_ONLY'); }
      if (t.h === TEST_HOST && !isRead(t.m) && !isOpen()) throw lockedError();
      return xSend.apply(this, arguments);
    };
  }
  if (navigator.sendBeacon) {
    var realBeacon = navigator.sendBeacon.bind(navigator);
    navigator.sendBeacon = function (u, d) { var h = hostOf(u); if (otherSupabase(h)) { seen.blocked++; return false; } if (h === TEST_HOST && !isOpen()) { lockedError(); return false; } return realBeacon(u, d); };
  }
  var RealWS = window.WebSocket;
  window.WebSocket = function (u, p) { if (otherSupabase(hostOf(u))) { seen.blocked++; throw new Error('PR7_TEST_ONLY'); } return p === undefined ? new RealWS(u) : new RealWS(u, p); };
  window.WebSocket.prototype = RealWS.prototype;
  function paint() {
    if (!bar) return;
    var open = isOpen();
    bar.style.background = open ? '#2f6b3f' : '#b5372e';
    bar.textContent = (open ? '已確認連到測試專案 ' + TEST_HOST + '（本輪 ' + RUN + '）・ 送出鎖：已解開'
                            : (state === 'pending' ? '確認中・ 送出鎖：鎖住，現在送出會被擋下' : '還沒確認連到測試專案・ 送出鎖：鎖住，系統會擋下所有送出')) +
      ' ・ PR #7 候選版 v' + VER + ' ・ 用戶端連線：' + (clientHost || '未知') +
      ' ・ 測試庫請求 ' + seen.test + '、擋下非測試庫 ' + seen.blocked + '、鎖住擋下送出 ' + seen.locked;
  }
  function readClientHost() {
    try { var c = (typeof sb !== 'undefined' && sb) ? (sb.supabaseUrl || (sb.rest && sb.rest.url) || '') : ''; clientHost = hostOf(c); } catch (e) { clientHost = ''; }
  }
  function verify() {
    var my = ++seq;
    state = 'pending'; paint();   // 重新確認一開始就上鎖
    function settle(s) { if (my !== seq) return; state = s; if (s === 'ok') okAt = Date.now(); paint(); }
    realFetch('https://' + TEST_HOST + '/rest/v1/rpc/fn_pr7rd_marker', { method: 'POST',
      headers: { 'apikey': window.YUGYM_CONFIG.anonKey, 'Authorization': 'Bearer ' + window.YUGYM_CONFIG.anonKey, 'Content-Type': 'application/json' }, body: '{}' })
      .then(function (r) { return r.ok ? r.json() : null; })
      .then(function (j) {
        var markerOk = !!(j && j.run_id === RUN && j.project === 'yugym-sprint3-test');
        function finish() { readClientHost(); settle(markerOk && clientHost === TEST_HOST ? 'ok' : 'fail'); }
        if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', finish); else finish();
      })
      .catch(function () { settle('fail'); });
  }
  window.__pr7Gate = { state: function () { return state; }, open: isOpen, seen: seen };
  if (location.protocol !== 'http:' || !/^(127\.0\.0\.1|localhost|10\.|172\.(1[6-9]|2\d|3[01])\.|192\.168\.)/.test(location.hostname)) {
    window.YUGYM_CONFIG = null;
    state = 'fail';
    document.write('<div style="position:fixed;inset:0;z-index:2147483647;background:#b5372e;color:#fff;font:600 18px/1.6 sans-serif;padding:32px">請用 serve-candidate-test.ps1 開啟。</div>');
    try { window.stop(); } catch (e) {}
    return;
  }
  verify();
  document.addEventListener('DOMContentLoaded', function () {
    bar = document.createElement('div');
    bar.id = 'pr7-test-bar';
    bar.style.cssText = 'position:fixed;left:0;right:0;bottom:0;z-index:2147483647;color:#fff;font:600 12px/1.4 sans-serif;text-align:center;padding:4px 6px;pointer-events:none;';
    document.body.appendChild(bar);
    paint();
    setInterval(paint, 2000);
    setInterval(verify, 60000);
    setInterval(function () { if (state === 'fail') verify(); }, 10000);
  });
})();
'@
$Config = $Config.Replace('__URL__', $TestUrl).Replace('__ANON__', $TestAnon).Replace('__HOST__', $TestHost).Replace('__RUN__', $RunId).Replace('__VER__', $Ver)
Set-Content -Path (Join-Path $Site "config.js") -Value $Config -Encoding UTF8

# 3. 檔案白名單：網址路徑完全相符才送，其他一律 404
$Files = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([System.StringComparer]::Ordinal)
foreach ($f in @("index.html","config.js","sw.js","manifest.json","icon-192.png","icon-512.png")) { $Files["/$f"] = Join-Path $Site $f }
$Files["/"] = Join-Path $Site "index.html"
$ImgExt = @(".png",".jpg",".jpeg",".svg",".webp",".gif")
$ImgDir = Join-Path $Site "img"
if (Test-Path $ImgDir) {
  $SitePrefix = ([System.IO.Path]::GetFullPath($Site)).TrimEnd('\') + '\'
  Get-ChildItem -Path $ImgDir -Recurse -File | Where-Object { $ImgExt -contains $_.Extension.ToLowerInvariant() } | ForEach-Object {
    $Rel = $_.FullName.Substring($SitePrefix.Length).Replace('\', '/')
    if ($Rel -match '^[A-Za-z0-9._/-]+$') { $Files["/$Rel"] = $_.FullName }
  }
}
$Mime = @{ ".html"="text/html; charset=utf-8"; ".js"="text/javascript; charset=utf-8"; ".json"="application/json; charset=utf-8"; ".png"="image/png"; ".jpg"="image/jpeg"; ".jpeg"="image/jpeg"; ".svg"="image/svg+xml"; ".webp"="image/webp"; ".gif"="image/gif" }
$Csp = "connect-src 'self' $TestUrl wss://$TestHost; object-src 'none'; base-uri 'self'; frame-ancestors 'none'"

function Send($Stream, [int]$Status, [string]$Reason, [string]$Type, [byte[]]$Body, [bool]$HeadOnly) {
  $H = "HTTP/1.1 $Status $Reason`r`nContent-Type: $Type`r`nContent-Length: $($Body.Length)`r`nCache-Control: no-store`r`nX-Content-Type-Options: nosniff`r`nReferrer-Policy: no-referrer`r`nContent-Security-Policy: $Csp`r`nConnection: close`r`n`r`n"
  $Hb = [System.Text.Encoding]::ASCII.GetBytes($H)
  $Stream.Write($Hb, 0, $Hb.Length)
  if (-not $HeadOnly) { $Stream.Write($Body, 0, $Body.Length) }
}

# 4. 啟動
$Listener = [System.Net.Sockets.TcpListener]::new($Bind, $Port)
$Listener.Start()
Write-Host "PR #7 候選版 v$Ver（只連測試專案 $TestHost，本輪 $RunId）已啟動。"
if ($PhoneIP -eq "") {
  Write-Host "只開本機：桌機開 http://127.0.0.1:$Port/"
  $Cand = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.IPAddress -match '^(10\.|172\.(1[6-9]|2\d|3[01])\.|192\.168\.)' } | ForEach-Object { $_.IPAddress })
  if ($Cand.Count -gt 0) { Write-Host ("要給手機點驗，關掉這個視窗後改用 -PhoneIP 指定這台電腦的私人網路位址，例如：" + ($Cand -join '、')) }
} else {
  Write-Host "只開 $PhoneIP：桌機和手機都開 http://${PhoneIP}:$Port/ （127.0.0.1 不開）"
}
Write-Host "畫面底部要是綠色「已確認連到測試專案・送出鎖：已解開」才開始點驗；不是綠色時系統會擋下所有送出。點驗完關掉這個視窗即停止。"

$Bad = [System.Text.Encoding]::UTF8.GetBytes("Not found")
while ($true) {
  $Client = $Listener.AcceptTcpClient()
  try {
    $Client.ReceiveTimeout = 5000
    $Stream = $Client.GetStream()
    $Buf = New-Object byte[] 8192
    $Read = $Stream.Read($Buf, 0, $Buf.Length)
    if ($Read -le 0) { continue }
    $Lines = [System.Text.Encoding]::ASCII.GetString($Buf, 0, $Read) -split "`r?`n"
    $Parts = $Lines[0] -split " "
    $HostHeader = ""
    foreach ($L in $Lines) { if ($L -match '^(?i)host:\s*(\S+)\s*$') { $HostHeader = $Matches[1].ToLowerInvariant(); break } }
    if ($Parts.Length -lt 3 -or ($Parts[0] -ne "GET" -and $Parts[0] -ne "HEAD")) { Send $Stream 405 "Method Not Allowed" "text/plain; charset=utf-8" $Bad $false; continue }
    if ($HostOk -notcontains $HostHeader) { Send $Stream 403 "Forbidden" "text/plain; charset=utf-8" $Bad $false; continue }
    $Target = $Parts[1].Split("?")[0].Split("#")[0]
    $HeadOnly = ($Parts[0] -eq "HEAD")
    if (-not ($Target -match '^/[A-Za-z0-9._/-]*$') -or -not $Files.ContainsKey($Target)) { Send $Stream 404 "Not Found" "text/plain; charset=utf-8" $Bad $HeadOnly; continue }
    $File = $Files[$Target]
    $Ext = [System.IO.Path]::GetExtension($File).ToLowerInvariant()
    $Type = if ($Mime.ContainsKey($Ext)) { $Mime[$Ext] } else { "application/octet-stream" }
    Send $Stream 200 "OK" $Type ([System.IO.File]::ReadAllBytes($File)) $HeadOnly
  } catch {} finally { $Client.Close() }
}
