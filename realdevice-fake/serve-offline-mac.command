#!/bin/bash
# 手機端整合離線對照頁（Mac）：只把同資料夾的 yugym-mobile-offline.html 開給「這台 Mac」或「同一個 Wi‑Fi 的手機」看。
# 完全假資料、沒有登入、不連任何資料庫。只送這一個檔案，其他路徑一律 404；只接受 GET／HEAD。
# 用法：在「終端機」執行
#   bash serve-offline-mac.command              → 只給這台 Mac：http://127.0.0.1:8769/
#   bash serve-offline-mac.command 192.168.1.23 → 給手機：手機開 http://192.168.1.23:8769/（位址要是這台 Mac 的私人網路位址）
# 需要 python3（macOS 沒有時會跳出安裝「命令列工具」的視窗）。這支腳本沒有在 Mac 上實際跑過。
cd "$(dirname "$0")" || exit 1
IP="${1:-127.0.0.1}"
if [ ! -f yugym-mobile-offline.html ]; then echo "找不到 yugym-mobile-offline.html，請放在同一個資料夾"; exit 1; fi
case "$IP" in
  127.0.0.1|10.*|192.168.*|172.1[6-9].*|172.2[0-9].*|172.3[0-1].*) ;;
  *) echo "只接受 127.0.0.1 或私人網路位址（10.／172.16–31.／192.168.）"; exit 1;;
esac
if [ "$IP" != "127.0.0.1" ] && ! ifconfig 2>/dev/null | grep -q "inet $IP "; then
  echo "這台 Mac 沒有 $IP 這個位址。這台的位址："; ifconfig 2>/dev/null | awk '/inet /{print "  "$2}'; exit 1; fi
command -v python3 >/dev/null || { echo "需要 python3"; exit 1; }
echo "離線對照頁：http://$IP:8769/   （關掉這個視窗就停止）"
echo "快速場景：網址後面加 ?scene=1 到 ?scene=5"
exec python3 -I - "$IP" <<'PY'
import http.server, sys, os
F=os.path.abspath('yugym-mobile-offline.html'); IP=sys.argv[1]; HOSTS={IP+':8769'}
if IP=='127.0.0.1': HOSTS|={'localhost:8769'}
CSP="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data: blob:; media-src blob:; connect-src 'none'; font-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
class H(http.server.BaseHTTPRequestHandler):
    def _send(self, body):
        if self.headers.get('Host','') not in HOSTS: self.send_error(421); return
        if self.path.split('?')[0] not in ('/','/index.html','/yugym-mobile-offline.html'): self.send_error(404); return
        data=open(F,'rb').read()
        self.send_response(200)
        for k,v in (('Content-Type','text/html; charset=utf-8'),('Content-Length',str(len(data))),('Cache-Control','no-store'),('Content-Security-Policy',CSP),('X-Content-Type-Options','nosniff'),('Referrer-Policy','no-referrer')): self.send_header(k,v)
        self.end_headers()
        if body: self.wfile.write(data)
    def do_GET(self): self._send(True)
    def do_HEAD(self): self._send(False)
    def log_message(self,*a): pass
http.server.ThreadingHTTPServer((IP,8769),H).serve_forever()
PY
