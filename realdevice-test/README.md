# PR #7 真機點驗候選版（只連測試專案）

- **這個分支 `claude/venue-whole-hour-rc` 只給點驗，不要合併、不要推到 master。** 內容＝PR #7（`claude/venue-whole-hour`）＋這個資料夾＋候選用的 `config.js`。
- 候選版號：**v261221.1722**（正式站是 v261221.1524）。已接上正式主分支 11dd93a（含桌機簽到小圓勾）。
- 本輪識別碼：**pr7rd-r4-20261221**。

## 連線
- 這個分支的 `config.js` **不含任何資料庫設定**（正式庫的網址和金鑰已拿掉）。直接雙擊 `index.html` 只會看到紅色停止畫面，不會連任何資料庫。
- `serve-candidate-test.ps1` 在 `%TEMP%\yugym-pr7-candidate` 另外組出網站，`config.js` 換成只連測試專案 yugym-sprint3-test（kucvxpjatptfckhlxptj）。
- 三層把關：
  1. 伺服器送 `Content-Security-Policy: connect-src 'self' https://kucvxpjatptfckhlxptj.supabase.co wss://…`，瀏覽器不准連其他主機。
  2. 候選頁的 `config.js` 包住 fetch／WebSocket，連其他 Supabase 專案（含正式庫）一律擋下並計數。
  3. 開頁後呼叫只存在測試庫的 `fn_pr7rd_marker()`，回傳本輪識別碼、而且頁面實際的 Supabase 用戶端也指向測試專案，底部條才轉綠：「已確認連到測試專案…（本輪 pr7rd-r4-20261221）・ 用戶端連線：… ・ 測試庫請求 N、擋下 M」。
- **底部條不是綠色，就不要送任何預約。** 檔案不是從啟動腳本開的（例如雙擊、file://）也會停在紅色畫面。

## 開啟方式（Windows）
1. GitHub 這個分支 → Code → Download ZIP，解壓縮。打開 `realdevice-test` 資料夾 → 空白處按右鍵 →「在終端機中開啟」。
2. **只在桌機點驗**（預設只開本機 127.0.0.1，同網路的其他裝置連不到）：
   `powershell -ExecutionPolicy Bypass -File .\serve-candidate-test.ps1`
   → 桌機開 `http://127.0.0.1:8766/`
3. **要用手機點驗**：先關掉上一步的視窗，指定這台電腦自己的私人網路位址（腳本沒加參數時會列出可用的位址）：
   `powershell -ExecutionPolicy Bypass -File .\serve-candidate-test.ps1 -PhoneIP 192.168.1.23`
   → 桌機和手機都開 `http://192.168.1.23:8766/`（這時 127.0.0.1 不開）。位址不是這台電腦的、或不在 10.x／172.16–31.x／192.168.x，腳本會停。Windows 防火牆詢問時只勾「私人網路」。
4. 伺服器只送白名單裡的檔案（index.html、config.js、sw.js、manifest.json、兩個 icon、img 資料夾裡的圖片），網址完全相符才送，其他一律 404；只收 GET／HEAD，Host 不是上面那個位址也擋。
5. 點驗完關掉視窗即停止；暫存資料夾 `%TEMP%\yugym-pr7-candidate` 可直接刪。

## 測試帳號（測試專案既有）
- 櫃檯：帳號 `fd`（櫃台F）；會員：手機 `0900000001`（一般會員）。密碼用測試專案原本的；Claude 不經手密碼。

## 假資料與本輪紀錄（測試專案，2026-12-29 週二）
- `setup_test.sql`：建本輪紀錄（`_vwh_rd_run`、`_vwh_rd_ids`）、只記錄 ID 的觸發器 `trg_pr7rd_capture`、標記函式 `fn_pr7rd_marker`、清理函式 `fn_pr7rd_cleanup`，並放占位課 13 筆＋沒台號舊課 1 筆、補 multi／group 場地、會員自主訓練票改 5 堂／2027-01-31。改之前與改之後的票券、場地整列都存進本輪紀錄。**測試專案已在 12/21 跑過（接手 06:11 那一包，沒有重放資料），不用再跑。**
- 點驗期間新增的預約，只要日期是 12/29、或由兩個測試帳號建立，觸發器就把 ID 記進本輪清單（只記錄，不改任何欄位）。櫃檯請排「教練C」、會員「一般會員」、私人教練票 `TK-mrudybzs5af0`（7 堂），只排 12/29。
- `check_test.sql`（只讀）：本輪清單裡每筆預約的台號、狀態，兩張票的現在堂數、準備後堂數、本輪增減。

## 清理（點驗完才跑）
1. 先跑 `preview_cleanup_test.sql`（只讀），看會刪哪些預約 ID、哪些扣堂紀錄、票券要放回什麼值。
2. 再跑 `cleanup_test.sql`：
   - 只刪本輪清單裡的預約 ID 和這些 ID 的扣堂紀錄；12/29 上不在清單裡的預約不動。
   - 票券只在「現在堂數＝準備後堂數＋本輪扣堂紀錄的增減」、沒有本輪以外的紀錄、其他欄位沒被改時，才放回準備前的值（自主訓練票 2 堂／2026-07-23，私人教練票 7 堂／2027-01-17）。對不上就整支停下，什麼都不動，並列出哪裡對不上。
   - 準備時補的 multi、group 場地，只在沒被改過、也沒有本輪以外的預約用到時才拿掉（測試專案目前還有本輪以外的預約用到，所以會保留）。
   - 最後拿掉觸發器、函式和本輪紀錄表。
