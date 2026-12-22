# 複製正式庫結構（只有結構，沒有資料）——給魚先森

⚠ 未執行。免費組織和新專案要等核准才建。新專案選東京區、Postgres 17，和正式庫一樣。下面的指令只讀正式庫、不改正式庫。

需要：Supabase CLI、正式庫和新專案的資料庫密碼（在 Supabase 後台 Settings → Database 看得到，密碼只留在你自己電腦）。

```bash
# 1. 只匯出正式庫的結構（不含任何資料列）
supabase db dump --db-url "postgresql://postgres:【正式庫密碼】@db.rlpiomzplckzqnqrvrwc.supabase.co:5432/postgres" -f prod_schema.sql

# 2. 打開 prod_schema.sql 確認裡面沒有 INSERT／COPY 資料（只有 CREATE、ALTER、GRANT、POLICY）

# 3. 套到新專案（新專案的連線字串在它自己的 Settings → Database）
psql "postgresql://postgres:【新專案密碼】@db.【新專案代號】.supabase.co:5432/postgres" -f prod_schema.sql
```

完成後告訴我新專案的代號，我會只讀核對：資料表數量、RLS 規則數量、觸發器數量和正式庫一樣，再請你核准跑假資料。
