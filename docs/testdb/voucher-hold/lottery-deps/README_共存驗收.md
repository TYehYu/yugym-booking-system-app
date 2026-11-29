# 抽獎相依與折抵券共存驗收準備（測試庫 kucvxpjatptfckhlxptj）

**背景**：Codex 前置診斷確認測試庫**沒有** `fn_lottery_award`／`fn_lottery_fix`（也就沒有 `trg_lottery_gate_*`、`lottery_ops`），所以還不能聲稱已驗證與正式庫的抽獎觸發器共存。
本資料夾放的是**抽獎模組既有的、已有目標守門的套用／回復／唯讀核對檔（原檔逐字複製，來自 docs/handoff/lottery-award/）**——本案沒有改寫抽獎任何邏輯；
Codex 要驗共存，必須先在測試庫裝上它們（這是測試庫落後正式庫的部分），再裝折抵券。

| 檔 | 用途 |
|---|---|
| `01_apply_TESTDB.sql` | 安裝抽獎：`lottery_ops` 證據表＋`fn_lottery_prize/award/fix/ops_guard/gate_tk/gate_log/gate_pu`＋3 個 `trg_lottery_gate_*`。內含 sysid 守門（只能在測試庫）、前置必須是「完全沒裝過」、套用後逐項指紋判定 |
| `03_rollback_TESTDB.sql` | 回復抽獎：先逐項核對是我們那版（本體 md5、ACL、觸發器綁定、啟用狀態）才刪；**不刪 `lottery_ops`（證據表，設計如此）** |
| `02_verify_readonly_TESTDB.sql` | 唯讀核對 |

## 建議順序（每一步之間用 `snapshot_readonly.sql` 唯讀存檔）
1. **基準快照 B0**（尚未暫裝任何東西）：`snapshot_readonly.sql` → `base.json`。
2. `deps_install_TESTDB.sql`（缺 `members.credit_balance`／`ticket_grant_requests.filled_by,filled_at`／`member_credits`；manifest 標 added／preexisting）。
3. `lottery-deps/01_apply_TESTDB.sql`（抽獎）。
4. **套用前快照 P**（此時快照含抽獎的觸發器與函式本體）→ `gen_guarded.js --env TESTDB --pre pre.json --post …` 產生守門檔。
5. 折抵券 `apply_TESTDB.sql` → 驗收（tests.sql、P1–P11、並行、故障、HTTP／實機）。
6. 回復：折抵券 `rollback_TESTDB.sql` → `cleanup_voucher_TESTDB.sql`（有資料需 `set yugym.vh_confirm_drop_data='1'`）→ `lottery-deps/03_rollback_TESTDB.sql` → `deps_cleanup_TESTDB.sql`。
7. `baseline_check_TESTDB.sql`（`gen_guarded.js --baseline base.json` 產生）確認回到原狀。
   注意：抽獎回復**刻意保留 `lottery_ops`**，所以含抽獎的完整回到基準，除快照涵蓋範圍外還會多一張 `lottery_ops`（空表或測試資料）——它是抽獎模組自己的證據表，請在報告中單獨列出，不當作本案殘留。

## 本機已驗證的共存行為（pglite；`tests/voucherholdpgtest.js` ⑭，兩種安裝順序都跑）
- 兩邊都套用成功；`member_tickets` 上 `trg_lottery_gate_tk`、`trg_guard_tickets`、`trg_vh_invariant_t`、`trg_vh_no_change_held` 並存。
- enforce 下 `fn_lottery_award`（SECURITY DEFINER）照常發抽獎券；抽獎折抵券能被本案結帳扣用。
- **共存發現的缺陷（已修）**：`fn_lottery_fix` 對券是「刪舊票→同 id 發新票」，原本可把「已被待結帳單預留」的 $300 教練課券換成按摩券，預留仍掛在同一個券 id；本案新增 `trg_vh_no_change_held`（BEFORE DELETE／換類型／換會員，對所有角色含 DEFINER 路徑），現在得到 `VOUCHER.HELD`，整筆回滾。預留釋放後更正照常可用。
- 兩個回復方向互不影響；抽獎觸發器函式本體被改／觸發器被停用 → 本案環境守門擋下。
- **未驗證**：真結構、真並行（抽獎登記與結帳同時動同一會員的券）、正式庫的抽獎物件實況。
