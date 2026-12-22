# 階段 ③：建立免費組織與測試專案（魚先森／魚太太在 supabase.com 自己按）

核准：魚先森 12/22 21:34「同意繼續」，限**免費組織＋一個測試專案、0 元**。
全程**不輸入信用卡、不按任何 Upgrade / Add-on / Compute 升級**。畫面只要出現要付費、要卡號、或價格不是 $0，就停下，截圖告訴 Claude。

## A. 建免費組織
1. 登入 https://supabase.com/dashboard
2. 左上角組織名稱旁的切換選單 → **New organization**
3. Name：`yugym-test-free`；Type：Personal（或 Company 都可）
4. Plan：選 **Free – $0 / month**
5. 按 Create organization。若要求填卡號或只能選付費方案 → 停下。

## B. 在這個免費組織建一個專案
1. 確認左上角現在是 `yugym-test-free`（**不是**原本的 yugym-booking-system）
2. **New project**
3. Name：`yugym-mobile-isolated`
4. Database password：自己產生一組，**只存在自己電腦／密碼管理器**，不要傳給 Claude 或貼到聊天
5. Region：**Northeast Asia (Tokyo)**
6. 畫面若有 Compute size，保持預設免費的那一個；有任何價格 > $0 → 停下
7. Create new project，等它變成綠燈 Healthy（約 1–2 分鐘）

## C. 建好後
- 告訴 Claude「建好了」即可。Claude 只會**唯讀**確認：組織方案是 Free、專案在東京、Postgres 17。
- 接著做 `1_schema_copy_steps.md`（魚先森複製結構）。

## 注意
- 免費方案限制：每位擁有者最多 2 個免費專案；一週沒使用會自動暫停（會寄信，可在 90 天內恢復，不收費）。
- 這個專案**不接** LINE、發票、金流、排程；Edge Functions 不部署。
- 原本的組織與兩個專案（正式庫、yugym-sprint3-test）完全不動。
