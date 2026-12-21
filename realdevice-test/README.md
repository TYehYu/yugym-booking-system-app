# PR #7 真機點驗候選版（只連測試專案）

- **這個分支 `claude/venue-whole-hour-rc` 只給點驗，不要合併、不要推到 master。** 內容＝PR #7（`claude/venue-whole-hour`）＋這個資料夾。
- 候選版號：**v261221.1403**（正式站是 v261221.1357）。已接上正式主分支 a0bde58（含桌機簽到小圓勾）。
- 連線：**只連測試專案 yugym-sprint3-test（kucvxpjatptfckhlxptj）**。`serve-candidate-test.ps1` 會在暫存資料夾組出網站，`config.js` 換成測試專案，正式站的 `config.js` 不動。
- 畫面底部有紅色橫幅「測試專案 kucvxpjatptfckhlxptj ・ PR #7 候選版 v261221.1403」。**沒看到橫幅就不要送任何預約。**

## 開啟方式（Windows 桌機，手機連同一個 Wi-Fi）
1. GitHub 這個分支 → Code → Download ZIP，解壓縮。
2. 打開解壓後的 `realdevice-test` 資料夾 → 空白處按右鍵 →「在終端機中開啟」，輸入：
   `powershell -ExecutionPolicy Bypass -File .\serve-candidate-test.ps1`
3. Windows 防火牆詢問時選「允許」（私人網路）。
4. 視窗會印出網址：桌機開 `http://127.0.0.1:8766/`，手機開 `http://<電腦IP>:8766/`。
5. 點驗完關掉視窗即停止；暫存資料夾在 `%TEMP%\yugym-pr7-candidate`，可直接刪。

## 測試帳號（測試專案既有）
- 櫃檯：帳號 `fd`（櫃台F）
- 會員：手機 `0900000001`（一般會員）
- 密碼用你們原本測試專案的密碼；Claude 不經手密碼。

## 假資料（測試專案，2026-12-29 週二）
- `setup_test.sql` 已跑過：占位課 13 筆（教練「管理員A」）、沒台號的舊課 1 筆（18:00，會員「一般會員」、教練「教練C」）；場地表補上訓練架 3 台、團課教室 1 間；會員自主訓練票 `TK-19f7aa9231bf8ff` 改成 5 堂、效期 2027-01-31（原 2 堂、2026-07-23）。
- 櫃檯點驗請排「教練C」、會員「一般會員」、私人教練票 `TK-mrudybzs5af0`（7 堂）。只在 12/29 排課。
- `check_test.sql`：隨時看 12/29 的預約、台號、兩張票的堂數和扣堂紀錄（Supabase SQL Editor，測試專案）。
- `cleanup_test.sql`：點驗完只清本輪——12/29 的預約與它們的扣堂紀錄、兩張票放回原值、補上的場地拿掉。
