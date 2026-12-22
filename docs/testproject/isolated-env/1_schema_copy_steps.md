# 複製正式庫結構（只有結構，沒有資料）——給魚先森

狀態：免費組織 `yugym-test-free`、專案 `yugym-mobile-isolated` 已建（12/22 21:48 確認 Free、東京、PG17）。本頁尚未執行。最小必要範圍見 `MINIMAL_SCOPE.md`；要批准的事集中在 README「待批准事項」。
正式庫只授權**業主本人唯讀匯出結構**；密碼只留在你自己電腦，不寫進 repo、報告或聊天。

工具（12/22 Dot 已在 Mac 上核對，不需再安裝）：Homebrew、Colima（profile `yugym`，取代 Docker Desktop）、Supabase CLI 3.4.0、psql 17.12。
- 匯出前確認 Colima 在跑：`colima status -p yugym`。若 `supabase db dump` 說找不到 Docker，先執行 `export DOCKER_HOST="unix://$HOME/.colima/yugym/docker.sock"` 再跑。
- 兩個連線字串：各專案後台右上 **Connect** → **Session pooler**（一般家用網路用這個）。字串裡的 `[YOUR-PASSWORD]` 換成資料庫密碼。
  - 正式庫的資料庫密碼：用你手上原本的。**如果忘了，不要在正式庫按 Reset password**（那是改正式庫），先停下告訴我。
  - 新專案的資料庫密碼：建專案時你自己設的那組。

## 階段 A：匯出（只讀正式庫）
```bash
supabase db dump --db-url "【正式庫 Session pooler 連線字串】" -f roles.sql --role-only
supabase db dump --db-url "【正式庫 Session pooler 連線字串】" -f schema.sql
```
- 只跑這兩行。**不要**跑官方教學裡第三行 `--data-only`（那會匯出真實資料）。
- `supabase db dump` 預設只匯出結構，並自動排除 Supabase 自己管理的 schema（auth、storage、cron、vault 等）與保留角色。

## 階段 B：匯入前人工檢查（去敏與依賴）——任一項不符就停
1. 兩個檔案裡都**沒有** `INSERT`、`COPY … FROM stdin`（=沒有任何資料列）：`grep -nE "^(INSERT|COPY) " roles.sql schema.sql` 應該沒有輸出。
2. 沒有金鑰、密碼、網址：`grep -niE "secret|token|password|apikey|api_key|https?://" roles.sql schema.sql`，每一筆看過；正式庫 12/22 只讀檢查過，資料庫函式本身沒有呼叫外部網址（對外呼叫都在排程工作與 Edge Functions，兩者都不在這份檔案裡）。
3. 沒有 `cron.schedule(`：排程工作是資料，不該出現；有就停下告訴我。
4. 檔案開頭、結尾完整（最後一行是 dump 的結束註解），不是半份。
5. `roles.sql` 裡如果有 `PASSWORD` 字樣，停下告訴我（不要貼內容）。

## 階段 C：匯入新專案（失敗即停）
先**不要**開 `pg_cron`、`pg_net`（最小必要原則；共用測試專案也沒開，前端照常可用）。先跑 `0b_empty_check_readonly.sql` 確認是空庫再匯入。若匯入因缺 `cron`／`net` schema 失敗，整份會退回，停下回報，列為待批准事項，不自己開。

```bash
psql --single-transaction --variable ON_ERROR_STOP=1 \
  --file roles.sql --file schema.sql \
  --dbname "【新專案 Session pooler 連線字串】"
```
- `--single-transaction`＋`ON_ERROR_STOP=1`：只要有一行錯，兩個檔案整份退回，資料庫回到空的，**不會停在部分成功的結構上**。
- 常見錯誤（Supabase 官方文件列的）：`ALTER … OWNER TO "supabase_admin"` 權限不足、`cli_login_postgres` 角色授權失敗。遇到任何錯都**先停**，把錯誤訊息（不含密碼）傳給我，我確認要註解掉哪幾行再重跑；不要自己手動補一半。

## 階段 D：匯入後核對（只讀）
1. 在新專案跑 `4_env_check_readonly.sql`：每一列 `ok` 都要是 true（沒有真實資料、沒有排程、沒有金鑰、版本 17）。
2. 在正式庫和新專案各跑一次 `5_fingerprint_readonly.sql`，兩份結果逐列比對（欄位、RLS、每條規則內容、權限、每支函式內容與 security definer、觸發器、列舉）。12/22 正式庫基準：欄位 115 張表、RLS 108、規則 475、權限 186、函式 482、觸發器 192、列舉 15。**不以表數相同當完成**；有差異逐條列出，確認原因前不往下做。
3. 後台人工確認：Edge Functions 是空的、Authentication 沒設 LINE、沒有自訂網域。

## 重建與回退
- 新專案和正式庫、共用測試專案完全分開，回退只在新專案裡：Settings → General → **Reset database**（或刪掉專案重建），再從階段 C 重來。
- 正式庫只被讀，不需要回退。
