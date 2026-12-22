# 複製正式庫結構（只有結構，沒有資料）——給魚先森

⚠ 未執行。免費組織和新專案要等魚先森與魚太太核准才建。新專案選東京區、Postgres 17，和正式庫一樣。
正式庫只授權**業主本人唯讀匯出結構**；密碼只留在你自己電腦，不寫進 repo、報告或聊天。

需要：Supabase CLI、psql、正式庫和新專案的資料庫密碼（Supabase 後台 Settings → Database）。

## 階段 A：匯出（只讀正式庫）
```bash
supabase db dump --db-url "postgresql://postgres:【正式庫密碼】@db.rlpiomzplckzqnqrvrwc.supabase.co:5432/postgres" -f prod_schema.sql
```
`supabase db dump` 預設只匯出結構，不含資料列；Supabase 自己管理的 schema（auth、storage、cron、vault 等）不會匯出。

## 階段 B：匯入前人工檢查（去敏與依賴）——任一項不符就停
1. 檔案裡**沒有** `INSERT`、`COPY … FROM stdin`（=沒有任何資料列）：`grep -nE "^(INSERT|COPY) " prod_schema.sql` 應該沒有輸出。
2. 沒有金鑰、密碼、網址：`grep -niE "secret|token|password|apikey|api_key|https?://" prod_schema.sql`，每一筆看過；正式庫 12/22 只讀檢查過，資料庫函式本身沒有呼叫外部網址（對外呼叫都在排程工作與 Edge Functions，兩者都不在這份檔案裡）。
3. 沒有 `cron.schedule(`：排程工作是資料，不該出現；有就刪掉那幾行再繼續。
4. 檔案開頭、結尾完整（最後一行是 dump 的結束註解），不是半份。

## 階段 C：匯入新專案（失敗即停）
```bash
psql "postgresql://postgres:【新專案密碼】@db.【新專案代號】.supabase.co:5432/postgres" \
  --single-transaction -v ON_ERROR_STOP=1 -f prod_schema.sql
```
- `--single-transaction`＋`ON_ERROR_STOP=1`：只要有一行錯，整份退回，資料庫回到空的，**不會停在部分成功的結構上**。
- 失敗時把錯誤訊息（不含密碼）給我，我修好檢查清單再重跑階段 C；不要手動補一半。

## 階段 D：匯入後核對（只讀）
1. 在新專案跑 `4_env_check_readonly.sql`：每一列 `ok` 都要是 true（沒有真實資料、沒有排程、沒有金鑰、版本 17）。
2. 在正式庫和新專案各跑一次 `5_fingerprint_readonly.sql`，兩份結果逐列比對（欄位、RLS、每條規則內容、權限、每支函式內容與 security definer、觸發器、列舉）。12/22 正式庫基準：欄位 115 張表、RLS 108、規則 475、權限 186、函式 482、觸發器 192、列舉 15。**不以表數相同當完成**；有差異逐條列出，確認原因前不往下做。
3. 後台人工確認：Edge Functions 是空的、Authentication 沒設 LINE、沒有自訂網域。

## 重建與回退
- 新專案和正式庫、共用測試專案完全分開，回退只在新專案裡：Settings → General → **Reset database**（或刪掉專案重建），再從階段 C 重來。
- 正式庫只被讀，不需要回退。
