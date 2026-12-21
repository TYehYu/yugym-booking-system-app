# PR #7 真機點驗用候選版（只連測試專案 yugym-sprint3-test，絕不連正式庫）。
# 這個分支（claude/venue-whole-hour-rc）只給點驗，不要合併、不要推到 master。
#
# 用法（Windows 桌機，跟手機連同一個 Wi-Fi）：
#   1. 在這個資料夾按右鍵 → 「在終端機中開啟」，輸入：
#        powershell -ExecutionPolicy Bypass -File .\serve-candidate-test.ps1
#   2. Windows 防火牆問要不要允許，選「允許」（私人網路）。
#   3. 視窗會印出網址：桌機開 http://127.0.0.1:8766/ ，手機開 http://<這台電腦的IP>:8766/
#   4. 點驗完關掉這個視窗就停了。
# 畫面最上面有一條紅色橫幅「測試專案 kucvx… 候選版」，沒看到就不要送任何預約。
$ErrorActionPreference = "Stop"
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$Repo = Split-Path -Parent $Here
$Port = 8766
$TestUrl = "https://kucvxpjatptfckhlxptj.supabase.co"
$TestAnon = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Imt1Y3Z4cGphdHB0ZmNraGx4cHRqIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODQxODQ4MDEsImV4cCI6MjA5OTc2MDgwMX0.T6ztLSdX0rRXKMzg9LYgL3emjLqtGjb1ey5Mjjl05BU"

# 只把網站需要的檔案複製到暫存資料夾，config.js 換成測試專案、關掉離線快取（sw.js 空的）
$Site = Join-Path $env:TEMP "yugym-pr7-candidate"
if (Test-Path $Site) { Remove-Item -Recurse -Force $Site }
New-Item -ItemType Directory -Path $Site | Out-Null
foreach ($f in @("index.html","manifest.json","icon-192.png","icon-512.png")) { Copy-Item (Join-Path $Repo $f) $Site }
if (Test-Path (Join-Path $Repo "img")) { Copy-Item -Recurse (Join-Path $Repo "img") (Join-Path $Site "img") }
Set-Content -Path (Join-Path $Site "sw.js") -Value "" -Encoding UTF8
$Ver = (Select-String -Path (Join-Path $Site "index.html") -Pattern "^const APP_VERSION = '([^']+)'" | Select-Object -First 1).Matches[0].Groups[1].Value
if ($Ver -notmatch '^\d{6}\.\d{4}$') { throw "讀不到版號" }
$Config = @"
window.YUGYM_CONFIG = { url: '$TestUrl', anonKey: '$TestAnon', lineLiffId: '', lineLoginChannelId: '' };
(function(){
  if (window.YUGYM_CONFIG.url.indexOf('kucvxpjatptfckhlxptj') < 0) { document.write('<h1 style=\"color:red\">不是測試專案，停止</h1>'); throw new Error('NOT_TEST'); }
  document.addEventListener('DOMContentLoaded', function(){
    var b=document.createElement('div');
    b.textContent='測試專案 kucvxpjatptfckhlxptj ・ PR #7 候選版 v$Ver ・ 只用測試帳號與假資料';
    b.style.cssText='position:fixed;left:0;right:0;bottom:0;z-index:2147483647;background:#b5372e;color:#fff;font:600 12px/1.4 sans-serif;text-align:center;padding:4px 6px;pointer-events:none;';
    document.body.appendChild(b);
  });
})();
"@
Set-Content -Path (Join-Path $Site "config.js") -Value $Config -Encoding UTF8

$Mime = @{ ".html"="text/html; charset=utf-8"; ".js"="text/javascript; charset=utf-8"; ".json"="application/json; charset=utf-8"; ".png"="image/png"; ".jpg"="image/jpeg"; ".jpeg"="image/jpeg"; ".svg"="image/svg+xml"; ".webp"="image/webp" }
$Listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Any, $Port)
$Listener.Start()
Write-Host "PR #7 候選版 v$Ver（測試專案）已啟動。"
Write-Host "桌機： http://127.0.0.1:$Port/"
Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.IPAddress -notlike "127.*" -and $_.IPAddress -notlike "169.254.*" } | ForEach-Object { Write-Host ("手機（同一個 Wi-Fi）： http://" + $_.IPAddress + ":$Port/") }
Write-Host "點驗完關掉這個視窗即停止。"
$RootPath = [System.IO.Path]::GetFullPath($Site)
while ($true) {
  $Client = $Listener.AcceptTcpClient()
  try {
    $Stream = $Client.GetStream()
    $Buf = New-Object byte[] 8192
    $Read = $Stream.Read($Buf, 0, $Buf.Length)
    if ($Read -le 0) { continue }
    $Line = ([System.Text.Encoding]::ASCII.GetString($Buf, 0, $Read) -split "`r?`n")[0]
    $Parts = $Line -split " "
    $Path = if ($Parts.Length -ge 2) { [System.Uri]::UnescapeDataString($Parts[1].Split("?")[0]) } else { "/" }
    if ($Path -eq "/" -or $Path -eq "") { $Path = "/index.html" }
    $File = [System.IO.Path]::GetFullPath((Join-Path $Site ($Path.TrimStart("/").Replace("/", [System.IO.Path]::DirectorySeparatorChar))))
    if (!$File.StartsWith($RootPath) -or !(Test-Path $File -PathType Leaf)) { $Status = 404; $Type = "text/plain; charset=utf-8"; $Body = [System.Text.Encoding]::UTF8.GetBytes("Not found") }
    else { $Status = 200; $Ext = [System.IO.Path]::GetExtension($File).ToLowerInvariant(); $Type = if ($Mime.ContainsKey($Ext)) { $Mime[$Ext] } else { "application/octet-stream" }; $Body = [System.IO.File]::ReadAllBytes($File) }
    $Reason = if ($Status -eq 200) { "OK" } else { "Not Found" }
    $Head = [System.Text.Encoding]::ASCII.GetBytes("HTTP/1.1 $Status $Reason`r`nContent-Type: $Type`r`nContent-Length: $($Body.Length)`r`nCache-Control: no-store`r`nConnection: close`r`n`r`n")
    $Stream.Write($Head, 0, $Head.Length); $Stream.Write($Body, 0, $Body.Length)
  } catch {} finally { $Client.Close() }
}
