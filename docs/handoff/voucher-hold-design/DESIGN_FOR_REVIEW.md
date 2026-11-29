# 折抵券重複選用：設計 v3.1（本機已實作；尚未在任何資料庫執行）

基底：origin/master `5e10e76`（乾淨 worktree `vch1`）。v3.1 已在本機實作（SQL、前端、離線測試），**尚未在任何資料庫執行**；實作細節與交付清單見 `docs/handoff/voucher-hold-impl/README_交由Codex複審.md`。
v3 相對 v2 的變更標 ★：舊流程改為資料庫角色式阻擋（§7）、精確退回（§4b）、重放前驗證與操作鎖（§4）、後續工作改為可認領／可核對的工作表（§4c）、既有單據分類補齊（§6）。**狀態值不再改名**（`pending` 維持，見 §2、§7）。

## 0. v3.1 補充（本輪六項要求，已落實到下列對應段落與程式）

1. **非結帳建票入口（§7）**：不再有「kind＋整份票券」的泛用入口。換票、App 訂單核發、舊系統匯入各自一支專用函式：換票以「舊票列（須 usable）＋方案列」推導新票；App 核發以 `purchase_applications` 列（pending／invoicing）＋方案列推導並同交易完成申請單；匯入僅管理員、只收明確參數並做上下限與分期加總一致性檢查。三者都驗在職身分、角色、資料關聯，票券內容全由函式組出。
2. **SECURITY INVOKER／DEFINER（§3、§7）**：角色守門輔助函式與所有守門觸發器、證據保護觸發器明確宣告 `security invoker`；需要讀 RLS 表的查詢經純查詢的 DEFINER 輔助函式（只回布林）。**既有 SECURITY DEFINER 入口**（扣堂、退票、卡位結算、抽獎、離場補償…）不被守門擋，改由**恆等式約束觸發器**（對所有角色生效、延後到交易結束檢查：每張券 active 預留 ≤ 剩餘張數）保證它們破壞不了預留；折抵券不被預約引用的前提由 `verify_readonly.sql` 前置核對（必須 0）。所有新 RPC 先驗在職身分（`fn_grant_actor`：employees 有對應 auth、status 非 inactive、resign_date 未到期）與角色，再驗閘門，再驗資料歸屬。
3. **發票（§4c）**：結果不明（逾時、非 issued、丟例外、本地已有追蹤列）一律 `unknown`，**禁止自動再開**；`unknown`／`failed` 只能由管理員附依據人工核對（查到＝done；確認查無＝回 pending）。`invoice_auto_retry` 預設 false，只有外部去重／安全重試依據驗證後才可能打開。資料庫唯一訂單號只防本地重複，不當作外部去重證明。**開立與退回的先後**：發票結果不明（claimed／unknown）或失敗原因不明 → 禁止退回；未開立 → 退回時取消開立工作；已開立 → 退回時登記作廢工作；退回後不得再開新發票。
4. **統一預留計算（§3、§6）**：唯一實作 `fn_voucher_free`（合格量 − 他單 active 預留；本單替換只排除自身一次）；預留、結帳（無單）、衝突指定、畫面可用量全部經它。案例：餘額 2、他單已預留 1、新單要 2 → `VOUCHER.HELD` 拒絕；餘額 2、自身已預留 1、改要 2 → 允許。
5. **發布方案（§7 上線順序）改為「短暫暫停相關寫入後切換」**：資料庫開關 `grant_flow_state.mode`：`legacy`（現狀，新函式拒用）→ `paused`（新函式與受保護寫入一律暫停，約幾分鐘）→ `enforce`（新流程啟用、守門生效）。順序：先套資料庫（預設 legacy，行為不變）→ 切 paused → 部署新前端 → 盤點與補預留 → 切 enforce。**新舊結帳從不並行**；只暫停相關寫入，其他功能不受影響。取消原本「記錄模式」。
6. **證據不可改寫（§4b、§7）**：`grant_ops`、`grant_undos` 不可 UPDATE／DELETE／TRUNCATE（連 SECURITY DEFINER 也不行）；帶 `｜gop:` 的帳本不可改刪；預留只能 active→consumed／released；退回保留原交易、另存 `grant_undos`（唯一 op_id），重送回傳原結果不重退。

## 1. `_grantIssue` 盤點（`index.html` 64805–64940）

「必要」＝本次結帳不成功就不該留下的資料庫寫入，必須同交易；「非必要」＝成功後補做、失敗不影響帳務正確。

| # | 步驟（現況） | 類型 | 歸屬 |
|---|---|---|---|
| 1 | 讀會員儲值金餘額；不足時**靜靜改小**折抵額並提示 | 讀＋隱性改金額 | 交易內重驗；不足改為整筆停止（行為變更，D1） |
| 2 | `member_tickets` 新增新票 | 寫 | 必要 |
| 3 | `ticket_logs` 寫 `grant` | 寫 | 必要 |
| 4 | 折抵券：逐張 `dbGet`→改→`dbPut`，每張再寫 `deduct`；**不足只 toast 就繼續**；失敗被 catch 吞掉 | 寫 | 必要（改為不足即整筆失敗） |
| 5 | 儲值金：`members.credit_balance` ＋ `member_credits` | 寫 | 必要（有用才寫） |
| 6 | `purchases` 新增（`dbPutPurchaseSafe` 會「拔欄位重寫」） | 寫 | 必要（函式內精確欄位） |
| 7 | 發票偏好寫回 `members.email／invoice_carrier`（不覆蓋既有值） | 寫 | 非必要，**冪等**，replay 時可安全重做（§4c） |
| 8 | `invIssueForPurchase`：先寫 `invoices`（prepared）→ 呼叫外部 → 更新 | 寫＋**外部呼叫** | 工作表 `invoice`（§4c） |
| 9 | 呼叫端：`ticket_grant_requests` 改 `issued` 並填 `ticket_id/reviewed_*/issued_at`（66226–66241；失敗只提示「勿再按」＝現行最大缺口） | 寫 | 必要 |
| 10 | 呼叫端：`contracts` 補 `ticket_id/expire_date/amount/note`（66245–66262，包在 `catch(_){}`，失敗無聲） | 寫 | 必要 |
| 11 | `pushNotification`；`askChargeUnpaid`（補扣未付款預約，互動式）；`dbCacheClear` | 寫／前端 | 通知＝工作表 `notify`（至多一次）；`askChargeUnpaid` 冪等可重做；快取刷新每次回應都做（§4c） |

**最小原子範圍＝ 2、3、4、5、6、9、10 ＋ 預留消耗 ＋ 操作紀錄 ＋ 後續工作表登記**。沒有使用的功能（無折抵券、無儲值金、無分期、無合約）對應步驟略過，行為與現在相同。

## 2. 資料模型

- `voucher_holds(request_id, ticket_id, qty, status, created_at, updated_at, ref_op)`：PK `(request_id, ticket_id)`；`status ∈ active | consumed | released`。
- `grant_ops(op_id pk, request_id unique null, member_id, actor, payload_hash, ticket_id, purchase_id, result jsonb, undone_at, undo_result jsonb, created_at)`：一次結帳一筆，`result` 精確記錄 `vouchers:[{ticket_id,n}]`、`credit_used`、各 id、金額。**退回與重放都只讀這裡**。
- ★ `grant_jobs(op_id, kind, state, claim_token, lease_until, attempts, result jsonb, updated_at)`：PK `(op_id, kind)`；`kind ∈ invoice | invoice_void | notify`；`state ∈ pending | claimed | done | failed | unknown`（§4c）。
- `ticket_grant_requests` 新增 `flow_ver`（2＝新流程）與 `hold_state`（`ok | conflict | none`）。★ **`status` 值不改名**：`fn_contract_window_check`、`fn_contract_adopt_holds`（`20261120_renewal_hold_slots.sql`）與前端 3 處讀取都以 `'pending'` 為準，改名會牽連它們；舊頁面的阻擋改由資料庫角色式守門負責（§7），不再靠狀態值。
- 三張新表依 2026-10-30 規矩：同一支 migration 內 enable RLS、policy、GRANT；**`authenticated` 對 `voucher_holds`／`grant_ops`／`grant_jobs` 不給任何寫入權限**（讀取也只經函式）；加 `trg_change_log`。

## 3. 函式與鎖順序

**全域鎖順序（所有函式一致，只准往下取）：**
L0 操作鎖 `pg_advisory_xact_lock(hashtextextended('grant_op:'||op,0))` → L1 `contracts` 該列（有合約時）→ L2 `ticket_grant_requests` 該列 → L3 `members` 該列 → L4 該會員折抵券 `member_tickets`（`id` 升序 `FOR UPDATE`）→（僅既有函式會碰）`bookings` 依 id 排序。
★ 與既有函式對齊：`fn_contract_adopt_holds` 鎖序為「合約→申請→預約」（見該 migration），是上列順序的子序列，新函式不碰預約，所以不會與它形成環。`voucher_holds` 不單獨鎖，只在持有 L4 時讀寫。
鎖等待一律 `lock_timeout 3s`（同既有函式），逾時回 `GRANT.BUSY`，前端可重試同一 `op`。

| 函式（皆 `SECURITY DEFINER`、`is_staff_desk()`、`search_path` 固定、`revoke from public/anon`） | 做什麼（單一交易） |
|---|---|
| `fn_grant_request_put(p_op, p_request, p_qty)` | 建立／修改待結帳單並預留：鎖 L0→L1→L2→L3→L4；可用量＝可用折抵券張數 −「他單 active 預留」；不足 → `VOUCHER.HELD`（回占用單號、客人、方案、張數）；足夠 → 依到期日、`id` 先到先配，替換本單 holds；`qty=0` 即釋放；同交易寫單據列（`flow_ver=2`）。 |
| `fn_grant_request_cancel(p_op, p_request, p_reason)` | 須 `pending`（已 `cancelled` 回重放；已 `issued` → `GRANT.ALREADY_ISSUED`）；status→`cancelled`、holds→`released`、刪除合約。**只有取消／駁回釋放預留。** |
| `fn_grant_checkout(p_op, p_request, p_payload)` | §4。 |
| `fn_grant_undo(p_op, p_undo_op)` | ★ §4b。 |
| `fn_grant_request_set_sign(p_request, p_kind, p_note)` | ★ 取代 `grantReqSetSign`／取消簽署方式（65408、65455）對單據的整列寫入：只改 `sign_type/note`，不碰受保護欄位。 |
| `fn_voucher_adjust(p_ticket, p_delta, p_reason)` | ★ 人工調整折抵券張數的唯一入口（遵守 L0–L4，不得調到低於 active 預留，寫 `ticket_logs adjust`）。 |
| `fn_ticket_swap`／`fn_ticket_issue_from_app`／`fn_ticket_legacy_import` | ★ v3.1：三個合法的**非結帳**購買型建票入口，各自由真實來源列推導票券內容（見 §0 第 1 項與 §7），取代 v3 的 `fn_staff_issue_ticket`。 |
| `fn_voucher_available(p_member, p_type)` | 唯讀：每張券剩餘、被他單占用、占用者；畫面顯示「已被合約 GR-xxx 占用 n 張」。 |
| `fn_grant_backfill_plan()`／`_apply(p_hash)`／`fn_grant_conflict_resolve(...)` | §6。 |

修改＝再呼叫 `put`；成功發放由 `checkout` **消耗**預留（holds→`consumed`），不是釋放。

## 4. 結帳 `fn_grant_checkout`

輸入：`p_op`（前端按下結帳前產生並存 `sessionStorage`，收到結果才清除）、`p_request`（直接發放可為空）、`p_payload`。

1. ★ **先驗身分與歸屬，再談重放**：`is_staff_desk()`；`p_payload.member_id` 必須等於單據（若有）的 `member_id`；`p_request` 若有，必須存在。任何一項不符 → 拒絕（不洩漏他人結果）。
2. ★ **L0 操作鎖**，之後依序取 L1→L2→L3→L4。
3. ★ **鎖後重讀**（雙重檢查）：再查一次 `grant_ops by op_id`、再查一次 `grant_ops by request_id`、再讀單據狀態。若已有成功結果：
   - 儲存的 `payload_hash`、`member_id`、`request_id` 與本次參數**全部一致** → 回傳原結果（`replayed:true`，含工作表目前狀態）。
   - ★ **同一 `op` 但參數不同 → `GRANT.OP_CONFLICT`（衝突，不重放、不執行）。**
   - `op` 不同但同單已成功（頁面重載遺失 op）→ 只在 `member_id` 與 `request_id` 一致時回傳同一張票與原結果。
   - 單已 `cancelled` 或從未成功 → 繼續或明確拒絕，不重放。
4. **重驗（任一失敗整筆 `RAISE`，無任何寫入；絕不改金額）**：單為 `pending`；有合約須已 `signed_at`；★**合約金額與期數強制一致**（`GRANT.CONTRACT_DRIFT`）；`voucherAmt=voucherN×300`、`paidAmount=dealAmount−voucherAmt`、期別金額加總等不變式；折抵券：本單 active holds ≥ `voucherN`、各券 `usable`、未過期、餘額 ≥ 預留，**不足 → `VOUCHER.INSUFFICIENT`**；儲值金不足 → `CREDIT.INSUFFICIENT`（D1）。
5. ★ **無單直接發放的並行**：`p_request` 為空時，L0（以 op）＋L3（以會員）把同一會員的所有結帳序列化；可用量＝餘額 −「他單 active 預留」；本次扣用量寫入 `result.vouchers`。同會員兩個不同 op 同時直接發放，後到者在 L3 等鎖，醒來重算可用量，不足即失敗；**相同 op**（雙擊）由 L0＋`grant_ops` 主鍵擋成一次。
6. **寫入**：新票、`grant` 帳、每張券 `deduct` 帳與餘額／狀態、儲值金與 `member_credits`、`purchases`、holds→`consumed`、單→`issued`、合約補關聯與金額註記、`grant_jobs`（依 payload 登記 `invoice`／`notify`，§4c）、`grant_ops` 結果。**ID 由 `p_op` 決定性產生**（`TK-`、`PUR-`、`INV-`…）。
7. 全部成功才 commit；任何一步例外整個回滾（含 holds 仍 active、工作表未登記）。

## 4b. ★ 新結帳的退回（採「接上精確退回」）

現行整筆退回（`_doSaleUndo`，約 51430）靠「`ticket_logs` 備註以『折抵 $300』開頭、時間晚於票建立」逐筆回沖，**沒有限定同一會員**，可能把他人的券一併還回。新結帳的票**不再走這段**：

- `fn_grant_undo(p_op, p_undo_op)`：同 §3 鎖序（L0→L1→L2→L3→L4）；驗權限與歸屬；重放規則同 §4（`undone_at` 已有 → 回原結果）；沿用現行資格（當天、票券未被使用，**以現行前端檢查為準，函式端同步強制**）。
- 同交易：依 `grant_ops.result.vouchers` **精確**把 `{ticket_id,n}` 加回並寫 `refund` 帳；依 `credit_used` 精確還儲值金（現行整筆退回**沒有**還儲值金，屬現行缺口，此處一併補上，列 D6）；刪除該 `purchases`；刪除合約；單據→`cancelled`（原因「當天整筆退回」）；票券→`refunded`、餘額 0；`grant_ops.undone_at`。外部發票作廢登記成 `grant_jobs(kind='invoice_void')`，同 §4c 規則。
- 前端 `openSaleUndo`／`_doSaleUndo`：票券有 `grant_ops` 紀錄 → 走新函式；**沒有紀錄的舊票**：若購買紀錄註記有「折抵券×N」→ 不再自動回沖，顯示「請至會員票券以〔調整折抵券〕處理」並連到 `fn_voucher_adjust`（僅部署當天仍在退回窗口內的舊票會遇到，隔天起自然消失）。
- 舊頁面誤用：見 §7（G2、G4、G5）。

## 4c. ★ 發票與必要後續工作的恢復

**分類（replay 時各自處理，不一律略過）：**

| 工作 | 性質 | replay 時 |
|---|---|---|
| 外部發票開立／作廢 | 外部副作用，必須恢復 | 讀 `grant_jobs`，未完成者由前端**認領**後續做 |
| 通知（`pushNotification`） | 至多一次，失敗不影響帳 | 只在工作表仍 `pending` 且成功認領時送一次；認領後失敗記 `failed`，不自動重試 |
| 發票偏好寫回、`askChargeUnpaid` | 冪等 | **每次回應（含 replay）都可再做**，結果相同 |
| 快取刷新（`dbCacheClear`） | 純前端 | **每次回應都做** |

**發票工作狀態機（`grant_jobs`，`kind='invoice'`）：**
1. 結帳交易內依 payload 判斷是否需要開立（`P.inv` 空／模式 none／實收 ≤0 → 不登記）；需要則寫 `state='pending'`。
2. **原子認領**：`fn_grant_job_claim(op, kind)` 單一 `UPDATE … WHERE state in ('pending','failed') OR (state='claimed' AND lease_until<now()) RETURNING`，只會有一個呼叫者拿到 `claim_token`；租約 3 分鐘。已有人持有未過期租約 → 回「處理中」，不重做。
3. **逾時核對**：認領到的是「租約已過期的 `claimed`」或曾有嘗試（`attempts>0`）→ 視為 `unknown`：**不得直接重開**，必須先以 `merchant_order_no`（＝`purchase.id`，由 op 決定）向綠界 `query`（沿用 `invRecoveredIssue`）：查到已開立 → 記 `done`；明確查無 → 才可開立；查詢失敗／結果不明 → 維持 `unknown`，轉人工核對（發票頁既有「待確認」清單）。
4. 開立：持 token 才能寫結果（`fn_grant_job_finish(op,kind,token,state,result)`，token 過期被拒）；成功 `done`，失敗 `failed`（可重試，仍須先經第 3 點核對）。
5. ★ **資料庫唯一訂單號（`invoices.merchant_order_no` unique）只保證本地不會有兩列，不能證明外部沒有重複開立**（外部可能已開成、本地尚未記錄）。因此外部去重依據是「開立前先查綠界」與「認領＋租約」；綠界是否對重複 `RelateNumber` 拒絕，列為**實作前須在綠界測試環境驗證的假設**，驗證前不得依賴。
6. 可見性：`fn_grant_jobs_open()` 列出未完成工作（`pending`／逾時／`unknown`／`failed`），併入既有發票待確認區；頁面關閉或回應遺失後，櫃檯仍能在清單看到並繼續。結帳回應與 replay 都帶工作狀態，畫面維持現行「發票待確認，勿另開新單」文案。

## 5. 防並行與重送

- 搶券：兩單同時 `put`／`checkout` 競爭同一批 L4 列 → 後到者等鎖，醒來重算可用量，不足即 `VOUCHER.HELD`／`INSUFFICIENT`。
- 同單雙擊／兩台機器：L0＋L2 序列化；第二個看到已成功結果 → 重放（已驗身分與參數）。
- 取消 vs 結帳：同鎖 L2，先到先贏；輸家得 `GRANT.CANCELLED`／`GRANT.ALREADY_ISSUED`。
- 死結：put／cancel／checkout／undo／adjust／backfill／resolve 全遵守 §3 鎖序，並與既有 adopt／卡位函式相容；`lock_timeout` 兜底。
- 前端 `onceAct` 只作 UI 防連點，冪等由 `p_op`＋資料庫負責。

## 6. 既有待審核單：盤點與銜接（不自動挑優先、不改已簽金額）

**步驟 0（唯讀，待授權；未執行）**：展開 `status='pending'` 的單：`payload->>'voucherN'`、`payload->'voucherTkIds'`、`contract_id`、合約 `signed_at/amount`、該會員同券種**所有**折抵券的 `status/sessions_remaining/expire_date`、既有 holds。實際 SQL 與專案 ID 授權時先列給你看。

**統一算法（以會員＋券種為單位）：**
- ★ 供給 S＝該會員該券種「`status='usable'`、`sessions_remaining>0`、`expire_date` 為空或 ≥ 今日」的券張數合計（**過期、`used_up`、`refunded`、非本人的券不計**；payload 的券 id 只是提示，不是限制）。
- ★ 同單自身預留：若單已有 active holds，其需求扣掉自身預留量再比較；比較時「他單預留」不含自己。
- 需求 N＝各待結帳單 `voucherN`（扣自身預留後）。

| 類 | 條件 | 處置 |
|---|---|---|
| A | `voucherN=0` | 標 `flow_ver=2`、無預留。 |
| B1 | 該群只有一張單用券，N ≤ S | 補預留（可跨多張券分配，依到期日先到先配）。 |
| ★B2 | **多單合計 ΣN ≤ S**（券可互相替代，分配不產生輸家） | 全部補預留；分配順序只用 `(requested_at, id)` 求決定性，**不構成優先權**，因為沒有任何單落空。 |
| ★C | **多單合計 ΣN > S**（含「一券兩單」） | 整群 `conflict`，**任何一單都不給預留**（連單獨足夠的那張也不給）。 |
| ★D | 單獨也不足（券已用掉、過期、退回、他人名下）或 payload 引用的券不屬於該會員 | `conflict`，標明原因與短少張數。 |
| ★E | 單已有自身 active 預留 | 重新核對預留仍有效（券仍足量、未過期）：有效 → 維持（冪等，重跑不重複）；失效 → 轉 D。 |

**補預留的鎖內重核對：** `fn_grant_backfill_apply(p_hash)` 先依 id 升序鎖全部目標單（L2）、再依 id 鎖會員（L3）、再依 id 鎖券（L4），**在鎖內重新計算每個群的分類與雜湊**；與 `plan` 當時的雜湊不同的群**整群跳過並回報**（不套用）；套用單位是整群，不會只補一半。`plan` 是乾跑（唯讀、可重複）。

**C／D 的出路只有人工明確操作：**
1. `fn_grant_conflict_resolve(winner_request, 備註)`（僅管理員）：記錄誰、何時、為何；只替**被指定的單**配預留（鎖內重驗可用量，不足即拒）；其餘維持 `conflict`，不被自動改單。
2. **未簽**合約的單可重選張數（`put`）；**已簽**的單不能改張數（金額已簽），只能取消（`cancel`，沿用「取消重開、重新簽署」）。
3. 在你決定前，補預留與標記都不動任何單據金額、合約、券餘額。

## 7. ★ 舊流程防護（資料庫角色式阻擋）

**原則**：不靠前端版本、不靠可自填旗標。守門以觸發器內的 `current_user` 判斷：瀏覽器請求經 PostgREST 一律以 `authenticated`／`anon` 身分執行，無法自行切換角色或設定連線變數；`SECURITY DEFINER` 函式內 `current_user` 為函式擁有者。守門函式 `fn_is_rpc_context()＝current_user not in ('authenticated','anon')`。`service_role`（伺服端金鑰，不在瀏覽器）視為可信；已核對 `docs/edge/*.ts` 與 `docs/edge-functions/*.ts` 不寫入下列受保護表／欄位（`line-*` 只寫 `notifications`、`members` 推播狀態）；**實作前須再唯讀列出線上已部署的 Edge Function 重新確認**。

**事實依據**（已讀碼確認）：`dbGet` 永遠直連資料庫（無快取），`dbGetAll` 才有快取與跨工作階段還原；因此舊頁面「列表」可能顯示過期的 pending 單，但審核／取消／存檔／承接卡位／設簽署方式都先 `dbGet` 再判斷。真正會用過期資料**寫回**的是兩處：整筆退回（用快取列表整列 `dbPut` 單據，51451–51455）與折抵券可用量（`refreshGrantVoucher` 讀快取的 `member_tickets`）。

**守門清單（皆 `BEFORE` 觸發器，只對 `authenticated`／`anon` 生效）：**

| # | 對象 | 規則 | 要擋的舊行為 |
|---|---|---|---|
| G1 | `ticket_grant_requests` | ① INSERT：若該 `id` 不存在 → 拒絕（`dbPut` 是 upsert，已存在的列走 UPDATE 比對）；② UPDATE：`flow_ver=2` 的列，受保護欄位（`status, payload, amount, ticket_id, contract_id, member_id, issued_at, reviewed_*, filled_*, hold_state`）若與舊值不同 → 拒絕；`sign_type, note` 可改；③ DELETE 拒絕。`flow_ver` 本身只能由函式設定。 | 舊頁面建單、改單、核准、取消，以及用**過期快取列整列寫回**（舊值與現值不同即被擋） |
| G2 | `member_tickets`（折抵券券種 `tt-discount-%`） | UPDATE 若 `sessions_remaining` 變動或 `status` 進出 `used_up` → 拒絕 | 舊頁面逐張扣券（讀改寫，可能覆蓋新流程的扣用）、舊整筆退回的「還券」 |
| G3 | `member_tickets` INSERT（`source='purchase'`） | 拒絕，若：(a) 票券種類別屬「私人教練／運動按摩」（折抵券只對這兩類有效，`VOUCHER_TT`，且不是折抵券自身），**不論會員有沒有預留**；或 (b) 該會員有 `flow_ver=2`、`pending`、`payload.plan.ticket_type_id` 與新票券種相同的單 | 舊的後台直接發放與舊核准（**第一個寫入就是這一筆**，在建票前即被擋） |
| G4 | `purchases`／`contracts` DELETE | 該列被 `grant_ops`（或 `flow_ver=2` 單）引用 → 拒絕 | 舊整筆退回刪除購買紀錄、作廢合約 |
| G5 | `member_tickets` UPDATE | 票券有 `grant_ops` 且 `undone_at` 為空，當天內把 `status` 改為 `refunded` → 拒絕 | 舊整筆退回最後一步（把新流程的票標為已退） |
| G6 | `voucher_holds`／`grant_ops`／`grant_jobs` | `authenticated` 無任何直接權限 | 前端／舊頁面竄改預留與操作紀錄 |

**合法寫入入口（唯一）：** 本文件 §3 的函式；既有 `SECURITY DEFINER` 函式（`fn_lottery_award`、`fn_hold_settle_new_ticket`、`fn_contract_adopt_holds`、`fn_refund_ticket`、`fn_desk_deduct_ticket` 等，本案不改其內容）；`service_role`。**不在此列、須改道的前端入口**：① 3 個非結帳的購買型建票（`_doSwapTicket`、`_issueTicketsFromApp`、`submitLegacyImport`）分別改呼叫 `fn_ticket_swap`／`fn_ticket_issue_from_app`／`fn_ticket_legacy_import`（v3.1：各自由真實來源列推導，不收整份票券，不再有泛用 `fn_staff_issue_ticket`）；② `grantReqSetSign`（65408）與取消簽署方式（65455）改呼叫 `fn_grant_request_set_sign`；③ 人工調整折抵券張數（實作時盤點全檔 12 處 `sessions_remaining=` 賦值，只有作用於折抵券券種者改道 `fn_voucher_adjust`）；④ 整筆退回（§4b）。

**逐條舊流程的第一個寫入點與結果：**

| 舊流程 | 第一個寫入點 | 結果 |
|---|---|---|
| 核准發放（含列表過期、`pending` 單） | 新增 `member_tickets`（購買型）→ **G3**；非折抵類別者亦被 (b) 擋 | 建票前被擋；錯誤文字為中文「舊版頁面已停用此操作，請重新整理後再試（GRANT.USE_RPC）」，舊頁面照原有 toast 顯示 |
| 存檔收款資訊／取消 | `ticket_grant_requests` upsert（改受保護欄位）→ **G1** | 單據寫入前被擋；取消流程在刪合約前失敗，合約不被刪 |
| 設簽署方式（舊版） | 先寫 `contracts`（`sign_type/signed_at/note`，不受保護）再寫單 | 不涉金額；若單據寫入因過期值被 G1 擋下，合約與單的簽署欄位可能暫時不一致——**無資金影響，殘留，可由管理員重選簽署方式修正** |
| 建立待審核單（舊版：先寫 `contracts` 再寫單） | `contracts` INSERT（不受保護）→ 單據 INSERT 被 **G1** 擋 | **殘留**：產生一份沒有單的未簽合約（會員簽不到）。以 `fn_grant_orphan_contracts()` 唯讀列出（未簽、無單、超過 1 天），由管理員人工刪除，不自動刪 |
| 後台直接發放（無單，PT／按摩類） | 新增 `member_tickets` → **G3(a)** | 建票前被擋（不論會員有無預留） |
| 後台直接發放（其他類別） | — | 舊行為不變：這些類別不會出現折抵券（`refreshGrantVoucher` 只對 `VOUCHER_TT` 兩類顯示），**因此不涉及本案的重複折抵**；其操作紀錄不在 `grant_ops`，不納入本案的重放／精確退回 |
| 舊版整筆退回新流程的票 | 先還券 → **G2**；刪購買紀錄／合約 → **G4**；單據 → **G1**；最後票券標 refunded → **G5**（不在個別 try/catch 內，外層顯示「退回失敗」） | 全部被擋；僅可能多一筆 `adjust 0` 的帳本備註，無金額或張數變動 |
| 舊頁面扣折抵券（任何來源） | `member_tickets` UPDATE → **G2** | 被擋 |

**上線順序（v3.1：短暫暫停後切換，新舊不並行）**：① 套用 migration（預設 `legacy`：新函式拒用、守門不擋，行為與現在完全相同）；② `fn_grant_flow_set('paused')`——相關寫入暫停（舊頁面與新函式都得到「系統升級中，請稍候」，其他功能不受影響）；③ 部署新前端；④ `fn_grant_backfill_plan()` 乾跑、人工核對；⑤ `fn_grant_backfill_apply(op, plan_hash)`（僅 paused 下可執行，鎖內重核對）；⑥ `fn_grant_flow_set('enforce')`（需先無未升級的 pending 單）；回復路徑為 `fn_grant_flow_set('legacy')`（需無有效預留與新流程待結帳單）再跑保全式回復檔。既有「新版本提示」保留，**但不當作安全邊界**。

## 8. 影響範圍

- **資料庫（皆需授權後先在測試庫驗）**：3 張新表、`ticket_grant_requests` 兩欄、約 13 支函式（含 `_orphan_contracts`、`jobs_open`、`job_claim/finish`）、6 組守門觸發器；不改既有 RLS／grants；不改既有 `SECURITY DEFINER` 函式內容。
- **前端**：`submitGrant` 直接發放；建約送審（64742–64765）；`grantReqSaveFill`／`_grantReqApprove`／`doGrantReqCancel`；`refreshGrantVoucher`、`openGrantApprove`（改讀 `fn_voucher_available`）；`grantReqSetSign`＋取消簽署（65408、65455）；`openSaleUndo`／`_doSaleUndo`（§4b）；3 個購買型建票入口（§7）；`invIssueForPurchase` 前加認領／核對；`p_op` 暫存；人工調整折抵券入口。`_grantIssue` 內扣券／建票／帳本／購買紀錄整段改為呼叫函式。
- **不動**：預約、簽到扣課、`fn_refund_ticket`、薪資、LINE 推播、行事曆、`status` 值。

## 9. 測試矩陣（全部在測試庫、用假資料；實作並獲授權後才執行；★ 為本版新增或強化）

| 類 | 案例 | 預期 |
|---|---|---|
| 一券兩單 | A 預留後，B 同券要（餘額不足） | B `VOUCHER.HELD`，列出 A；A 不變 |
| 取消釋放 | A 取消 → B 再 `put` | 成功；holds A=released、B=active；`issued` 不釋放、`checkout` 為 consumed |
| 修改 | A 改 0 張／過多張 | 0 釋放；過多拒絕且原預留不變 |
| 並行搶券 | 兩連線同時 `put`（其一鎖內 `pg_sleep`） | 恰一成功；總預留 ≤ 餘額 |
| 並行結帳×結帳 | 同單、不同 op 同時 | 一張票；第二個重放 |
| ★ 並行直接發放 | 同會員無單兩個不同 op 同時扣券 | L3 序列化；總扣用 ≤ 可用量；後到者失敗或減量不發生（不足即失敗） |
| ★ 同 op 雙擊 | 同 op 同時送兩次（無單與有單各測） | 一張票、一份帳 |
| 取消×結帳 | 同單同時 | 兩種先後都一致，不會「已取消卻發票」 |
| 死結 | 交叉呼叫 put／checkout／cancel／undo／adjust／backfill，另與既有 `fn_contract_adopt_holds` 同時 | 無死結（逾時 0） |
| 重送 | 同 op、同參數兩次 | 第二次 `replayed`，票、帳、券、購買各一份 |
| ★ 同 op 不同參數 | 同 op，金額或會員不同 | `GRANT.OP_CONFLICT`，無寫入 |
| ★ 越權／歸屬 | 非櫃台身分重放；他會員的 request；payload 會員與單不符 | 全部拒絕，不洩漏原結果 |
| 回應遺失 | commit 後丟棄回應，新 op 重試 | 回同一張票與原結果（含工作表狀態） |
| 中途故障 | 對 `member_tickets`／`ticket_logs`／`members`／`purchases`／`contracts`／單據／`grant_jobs` 各掛臨時觸發器強制例外 | 全回滾；券、holds（仍 active）、帳、單、工作表皆不變 |
| 餘額不足 | 結帳時券被調低／過期 | 整筆停止，單仍 `pending`、金額不變 |
| 儲值金 | 用量＞餘額 | `CREDIT.INSUFFICIENT`；沒用儲值金的單與現在逐欄相同 |
| 合約一致 | 已簽合約金額／期數與 payload 不符 | `GRANT.CONTRACT_DRIFT` |
| ★ 發票：回應遺失 | commit 後遺失回應；replay | 工作表仍 `pending` → 認領者唯一；開立一次 |
| ★ 發票：並行認領 | 兩個前端同時認領 | 恰一個拿到 token，另一個得「處理中」 |
| ★ 發票：租約逾時 | 認領後不回報，租約過期後再認領 | 先 `query` 核對；已開立→`done`；查無→才開立；查詢失敗→`unknown`，不重開 |
| ★ 發票：外部已成功、本地未記 | 模擬綠界已開立但 `grant_jobs` 仍 `claimed` | 核對後記 `done`，**不重複開立** |
| ★ 發票：重複訂單號（綠界測試環境） | 對同一 `RelateNumber` 重送 | 記錄綠界實際行為；在結論前不依賴「會被拒」 |
| ★ 通知／快取 | replay 兩次 | 通知至多一次；快取每次都刷新；冪等後續（偏好寫回、補扣提示）重做結果相同 |
| ★ 精確退回 | 同會員同券種有他人後續的 `deduct` 帳；對本單退回 | 只退本單 `result.vouchers` 的券與張數，他人不受影響 |
| ★ 退回重放／並行 | 同 undo op 兩次；退回×核准同時 | 一次退回；已退回不可再核准 |
| ★ 退回儲值金 | 單含儲值金折抵 | 精確還款（D6） |
| ★ 舊票退回 | 部署前建立、註記有「折抵券×N」的舊票 | 不自動還券，顯示人工處理指引 |
| 既有單據 | 假造 A／B1／B2／C／D／E（含已簽／未簽、過期券、跨券分配、自身預留） | 分類正確；B2 全補且不分先後；C 整群不補；D 標原因；E 冪等 |
| ★ 補預留鎖內重核對 | `plan` 後、`apply` 前改動券餘額／過期／新增一單 | 受影響群整群跳過並回報；其他群照常；重複 `apply` 不重複預留 |
| ★ 舊流程：無預留會員 | 舊版建單、舊版直接發放（PT／按摩，會員無任何預留） | 建票前被 G3 擋；非折抵類別行為不變 |
| ★ 舊流程：過期快取 pending | 以舊版程式碼＋過期列表：核准／存檔／取消／整筆退回的快取列寫回 | 皆被 G1／G3／G5 擋，單據與券不變；錯誤訊息可讀 |
| ★ 舊流程：退回新流程的票 | 舊版整筆退回 | G2／G4／G1／G5 全擋，僅 `adjust 0` 帳本；外層顯示失敗 |
| ★ 守門只認角色 | 以 `authenticated` 直接送 REST；嘗試送自填標頭／連線變數 | 仍被擋；函式內操作通過 |
| ★ 合法入口 | 換票、App 訂單核發、舊系統匯入、抽獎、卡位結算、簽署方式設定、人工調整折抵券 | 全部正常（經 `fn_staff_issue_ticket`、既有函式、`set_sign`、`voucher_adjust`） |
| ★ 殘留 | 舊版建單留下的孤兒合約 | `fn_grant_orphan_contracts()` 唯讀列出；不自動刪 |
| 無券路徑 | 無券、無儲值金、無分期、無合約 | 與現行結果逐欄相同 |
| 前端 | vm 測試：op 暫存／清除時機、replay 後只做冪等後續、訊息文案、`pending` 讀取點、`sessions_remaining=` 12 處盤點 | 通過 |

## 10. 需要你／Codex 決定

- D1　儲值金不足：現行是「靜靜改小再繼續」（等於默默改實收），本設計改為整筆停止。
- D2　★ 守門副作用：G3(a) 使「私人教練／運動按摩」類的購買型新票只能經新函式或 `fn_staff_issue_ticket`；G5 使新流程的票當天不能走舊的標 `refunded` 路徑（須用 `fn_grant_undo`）。是否接受；其他類別不受影響。
- D3　★（v3.1 已改）上線採「短暫暫停相關寫入後切換」，不再有新舊並行窗口；暫停期間（預估數分鐘）相關寫入會被明確拒絕。請確認可接受的暫停時段。
- D4　已簽且衝突的單只能取消重開；未簽的可重選張數。
- D5　無單直接發放（PT／按摩類）也走同一支結帳函式；其他類別維持原行為。
- D6　★ 新退回補上「還儲值金」（現行整筆退回不還）；是否同意此行為補正。

## 11. 順帶發現（不混入本案）

- 現行整筆退回還券以備註搜尋、未限定會員（本案以 §4b 避開，不修舊碼）。
- `grantReqSaveFill`／`_grantReqApprove`／`dbPutPurchaseSafe` 遇欄位缺失會「拔欄位重寫」，會掩蓋 schema 問題；改函式後這幾處自然消失。
- 整筆退回整列寫回快取中的單據（51451–51455）是過期寫回的樣板問題，G1 之後這條路對新流程單據無效，對舊（`flow_ver` 空）單據維持原樣。

## 12. v3.2 修正（回應 Codex 複審七項缺陷；細節與測例見 voucher-hold-impl README）

1. **預留替換**：`voucher_holds` 加世代 `gen`（PK＝(request_id, ticket_id, gen)；同單同券只能有一列 active 的部分唯一索引）。替換＝舊列釋放成 released（證據保留、不復活）、新增新世代 active。證據守門不放寬。
2. **退回資格**：`fn_grant_undo` 在鎖後資料上檢查「無未取消預約、無 deduct／refund 帳、餘額＝總堂數」，否則 `GRANT.TICKET_USED`，整筆不變。
3. **簽署與優惠規則下放後端**：`fn_grant_check_payload`（put 與結帳共用）驗不變式、分期結構與加總、教練課每 4 堂 1 張、金額吸收得了幾張；送簽（set_sign）把簽署條件存成 `signed_snapshot` 並鎖定，之後 put／結帳不得更動；結帳一律只用資料庫已保存的 payload，呼叫者內容（扣掉發票）必須一致（`GRANT.PAYLOAD_MISMATCH`）；前端核准前先 put 再結帳。
4. **升級盤點**：`fn_grant_backfill_apply(p_op, p_plan jsonb)` 帶入已審查的 plan，鎖內逐群重算雜湊；不符的群整群跳過並回傳差異；無券單只升級審查名單內者。
5. **發票輸入與操作 op**：結帳當下的發票輸入存入不可變的 `grant_invoice_inputs`；發票工作與偏好寫回只讀該處（`fn_grant_op_input`），重送換不掉；前端 op 改存 localStorage（30 分鐘），直接發放以內容指紋沿用同一個 op。
6. **認領×退回**：`job_claim／finish／resolve` 先取與結帳／退回同一把操作鎖；退回在鎖後 `for update` 讀發票工作狀態。
7. **無單逐券分配**：每張券可扣量＝剩餘 − 他單 active 預留。

**信任邊界**：證據表（grant_ops／grant_undos／grant_invoice_inputs／預留）的 UPDATE／DELETE／TRUNCATE 對**所有角色**都被觸發器擋下；但 `service_role`（伺服端金鑰，繞過 RLS）仍有 INSERT 權限（新表守則要求 service_role 不能缺權限）——**不得宣稱「只有 RPC 能新增證據」**，只能說「已寫入的證據不可被任何角色改寫或刪除；新增證據限於 SECURITY DEFINER 函式與持有 service_role 金鑰的伺服端程式」。已核對 `docs/edge` 的 Edge Function 不寫入這些表；上線前須再唯讀列出線上已部署的函式確認。


## 13. v3.3 補充（回應 REVIEW_v3_2；不改設計）
- 直接發放的「未確認銷售意圖」持久保存、**無到期**；逾時或重載先以 `fn_grant_op_status` 查原交易，只有使用者明確選「另建新銷售」才產生新 op。限制：意圖只存在同一瀏覽器（同源 localStorage）。
- 環境守門以叢集識別（system_identifier／專案代號／auth instance）＋釘選值取代單靠員工名單指紋；觸發器完整定義＋啟用狀態、依賴與觸發器函式本體＋owner＋ACL＋config、新表 RLS／政策／權限逐項比對。細節與測例見 voucher-hold-impl README §2b。

## 14. v3.4 補充（回應測試庫前置診斷；不改設計）
- 既有二參數取消入口（SECURITY DEFINER）不刪、不放行：本體搬到內部 core，原簽章改成依模式拒絕或轉交的薄包裝，回復逐字還原。
- 有有效預留的券不可被刪除或換類型／會員（`trg_vh_no_change_held`，含 DEFINER 路徑）——抽獎共存驗證發現。
- 環境守門以 `system_identifier`（必備、釘選）為叢集識別；測試庫缺相依結構以暫裝／精確清理檔處理，不改 migration 預檢。細節見 voucher-hold-impl README §2c。

## 15. v3.5 補充（回應 ACCEPTANCE_v34；不改設計）
- 可用 0 但有預留：折抵區仍顯示「可用 0、已占用 N」與單號／方案；讀取失敗明講，不當作沒有券。收款視窗分期折抵說明對齊每 4 堂 1 張（僅文字）。測試包補 invoices stand-in 與 bookings 必填夾具。

## 16. v3.6 補充（不改設計）
- 合約預覽／簽署內容的折抵張數改用與送出路徑、後端相同的規則（每期開通堂數每 4 堂 1 張＋這一期金額上限），不再寫死「分期一律 1 張」。

## 17. v3.7 補充（不改設計）
- 建票／單據寫入改為「只寫 JSON 有給的欄位」以保留資料庫預設值（正式 partners／no_refund NOT NULL）；分期票作廢時未使用堂數同時從總堂數扣掉（使用量不變），相容正式 `trg_tk_quota_guard`，不繞過任何守衛。

## 18. v3.8 補充（不改設計）
- 未繳清／未完全開通的分期票：後端拒絕換票與整筆退回（整筆不變），不另做分期移轉；v3.7「縮減總堂數」做法撤回。正式結帳仍只有 `fn_grant_checkout`；最終入口表見 voucher-hold-impl README §2h。
