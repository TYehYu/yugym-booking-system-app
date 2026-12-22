# PR #9 真機點驗用「假資料測試版」（不連任何資料庫，資料全部虛構、只在手機記憶體裡）。
# 這個分支（claude/mobile-qa-batch1-rc）只給點驗，不要合併、不要推到 master。
#
# 桌機點驗（預設只開本機 127.0.0.1）：
#   powershell -ExecutionPolicy Bypass -File .\serve-fake.ps1
#   → 桌機開 http://127.0.0.1:8767/
# 手機點驗（只開你指定的那一個私人網路 IP）：
#   powershell -ExecutionPolicy Bypass -File .\serve-fake.ps1 -PhoneIP 192.168.1.23
#   → 桌機和手機都開 http://192.168.1.23:8767/ （這時 127.0.0.1 不開）
#   IP 必須是這台電腦自己的、屬於 10.x / 172.16–31.x / 192.168.x 私人網段，否則腳本會停。
# 只送白名單裡的檔案，其他一律 404；只收 GET／HEAD。
# 瀏覽器只准從這台電腦載入任何東西（Content-Security-Policy default-src 'self'：連線、程式、字型、圖片都一樣），頁面裡的假資料層也會擋下所有外部連線。
# 啟動腳本沿用 PR #7 候選版（claude/venue-whole-hour-rc）的伺服器寫法，只改：不連測試專案、改送假資料層、換埠號 8767。
param([string]$PhoneIP = "")
$ErrorActionPreference = "Stop"
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$Repo = Split-Path -Parent $Here
$Port = 8767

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

# 2. 在暫存資料夾組出網站：index.html 的 supabase-js 換成假資料層；config.js 不含任何資料庫；sw.js 是空的（不做離線快取）
$Site = Join-Path $env:TEMP "yugym-pr9-fake"
if (Test-Path $Site) { Remove-Item -Recurse -Force $Site }
New-Item -ItemType Directory -Path $Site | Out-Null
foreach ($f in @("manifest.json","icon-192.png","icon-512.png")) { Copy-Item (Join-Path $Repo $f) $Site }
if (Test-Path (Join-Path $Repo "img")) { Copy-Item -Recurse (Join-Path $Repo "img") (Join-Path $Site "img") }
Copy-Item (Join-Path $Here "fake-supabase.js") $Site
$Html = [System.IO.File]::ReadAllText((Join-Path $Repo "index.html"), [System.Text.Encoding]::UTF8)
$Sb = '<script src="https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2"></script>'
$N = ([regex]::Matches($Html, [regex]::Escape($Sb))).Count
if ($N -ne 1) { throw "index.html 裡 supabase-js 的那一行應該剛好一行，實際 $N 行，停止" }
$Html = $Html.Replace($Sb, '<script src="./fake-supabase.js"></script>')
# 2b. 離線版（Dot 12/22 13:49）：外部字型、QR 碼套件、LINE SDK 這幾行拿掉，網頁完全不對外載入任何東西；
#     每一行都要剛好出現一次才換，對不上就停（避免換錯地方）。少掉的顯示功能列在 README「離線時少了什麼」。
$Strip = @(
  '<link rel="preconnect" href="https://fonts.googleapis.com">',
  '<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>',
  '<link href="https://fonts.googleapis.com/css2?family=Cormorant+Garamond:wght@400;500;600&family=Inter:wght@400;500;600;700&family=Noto+Sans+TC:wght@300;400;500;700;900&family=Noto+Serif+TC:wght@400;500;600&display=swap" rel="stylesheet">',
  '<script src="https://cdn.jsdelivr.net/npm/qrcodejs@1.0.0/qrcode.min.js"></script>',
  '<script src="https://static.line-scdn.net/liff/edge/2/sdk.js"></script>',
  '@import url("https://font.emtech.cc/css/GenSenRoundedTW");'
)
foreach ($s in $Strip) {
  $N = ([regex]::Matches($Html, [regex]::Escape($s))).Count
  if ($N -ne 1) { throw "index.html 裡這一行應該剛好一行，實際 $N 行，停止：$s" }
  $Rep = if ($s.StartsWith('@import')) { '/* 假資料離線版：拿掉外部字型 */' } else { '<!-- 假資料離線版：拿掉外部載入 -->' }
  $Html = $Html.Replace($s, $Rep)
}
$Head = $Html.Substring(0, $Html.IndexOf('<body'))
if ($Head -match '(?i)<(script|link)[^>]+(src|href)="https?://' -or $Head -match '(?i)@import\s+url\("https?://') { throw "頁首還有對外載入的 script／link／字型，停止" }
[System.IO.File]::WriteAllText((Join-Path $Site "index.html"), $Html, (New-Object System.Text.UTF8Encoding($false)))
Set-Content -Path (Join-Path $Site "sw.js") -Value "" -Encoding UTF8
Set-Content -Path (Join-Path $Site "config.js") -Value "window.YUGYM_CONFIG = { url: 'https://fake.invalid', anonKey: 'fake', lineLiffId: '', lineLoginChannelId: '' };" -Encoding UTF8
$Ver = (Select-String -Path (Join-Path $Site "index.html") -Pattern "^const APP_VERSION = '([^']+)'" | Select-Object -First 1).Matches[0].Groups[1].Value
if ($Ver -notmatch '^\d{6}\.\d{4}$') { throw "讀不到版號" }

# 3. 檔案白名單：網址路徑完全相符才送，其他一律 404
$Files = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([System.StringComparer]::Ordinal)
foreach ($f in @("index.html","config.js","sw.js","manifest.json","icon-192.png","icon-512.png","fake-supabase.js")) { $Files["/$f"] = Join-Path $Site $f }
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
$Csp = "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; font-src 'self'; img-src 'self' data: blob:; media-src 'self' blob:; connect-src 'self'; object-src 'none'; base-uri 'self'; form-action 'self'; frame-ancestors 'none'"

function Send($Stream, [int]$Status, [string]$Reason, [string]$Type, [byte[]]$Body, [bool]$HeadOnly) {
  $H = "HTTP/1.1 $Status $Reason`r`nContent-Type: $Type`r`nContent-Length: $($Body.Length)`r`nCache-Control: no-store`r`nX-Content-Type-Options: nosniff`r`nReferrer-Policy: no-referrer`r`nContent-Security-Policy: $Csp`r`nConnection: close`r`n`r`n"
  $Hb = [System.Text.Encoding]::ASCII.GetBytes($H)
  $Stream.Write($Hb, 0, $Hb.Length)
  if (-not $HeadOnly) { $Stream.Write($Body, 0, $Body.Length) }
}

# 4. 啟動
$Listener = [System.Net.Sockets.TcpListener]::new($Bind, $Port)
$Listener.Start()
Write-Host "PR #9 假資料測試版 v$Ver 已啟動（不連任何資料庫，所有資料都是虛構的）。"
if ($PhoneIP -eq "") {
  Write-Host "只開本機：桌機開 http://127.0.0.1:$Port/"
  $Cand = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.IPAddress -match '^(10\.|172\.(1[6-9]|2\d|3[01])\.|192\.168\.)' } | ForEach-Object { $_.IPAddress })
  if ($Cand.Count -gt 0) { Write-Host ("要給手機點驗，關掉這個視窗後改用 -PhoneIP 指定這台電腦的私人網路位址，例如：" + ($Cand -join '、')) }
} else {
  Write-Host "只開 $PhoneIP：桌機和手機都開 http://${PhoneIP}:$Port/ （127.0.0.1 不開）"
}
Write-Host "畫面底部會有紅色「假資料測試版・不連任何資料庫」條，按「切換」換角色、情境、模擬讀不到資料。點驗完關掉這個視窗即停止。"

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
