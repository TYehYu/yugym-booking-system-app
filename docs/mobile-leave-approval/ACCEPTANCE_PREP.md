# 教練本人課程請假（手機主管端）最小驗收準備清單

只是準備文件，**不是安裝或執行指令**。目前沒有安裝、匯入、建帳號、連線或送出任何東西；獨立免費測試環境（yugym-test-free／yugym-mobile-isolated）現況照 Dot 12/25 11:08 唯讀確認：public 沒有表、Auth 空、Storage 空、Edge Functions 未部署。下面每一步都要等業主一次核准後，由有權限的人在那個環境做。

## 1. 候選與回退
| 項目 | 內容 |
|---|---|
| 分支 | `claude/mobile-leave-approval-1400`（基底正式 `9004a78`／v261225.1400，index blob `f3fb7ebc`） |
| 範圍 | 只有 `index.html` 的手機畫面：`coachLeaveAskMgrPh`＋四個提示常數、調整課程清單的登記與復原兩列、指派代課裡的登記列、`bkCoachLeaveBtn`、登記確認視窗的主責／代課、`ashCoachLeaveUndoAsk` 的逐項內容與暫停鈕、樣式 `m-coach-leave-askmgr-261225` |
| 不動 | `bkCoachLeave`／`_bkCoachLeaveGo`／`_bkCoachLeaveUndo` 實際寫入、`fn_coach_leave_comp`、RLS、權限、通知、團課 24 小時規則、iPad 與桌機畫面 |
| 回退 | `git diff 9004a78 -- index.html` 反套後與正式相同（每次交件都驗過）；或刪 README「回退」段列的函式、常數、分支與樣式 |
| 桌機 | Work 的 R1 另做；兩邊顯示一致才評估上線 |

## 2. 這條流程在測試環境需要的東西（最小必要）
**資料表**（結構照正式，資料全合成）：`employees`（＋非管理員讀的 `employees_public` 檢視）、`members`、`ticket_types`、`member_tickets`、`bookings`、`ticket_logs`、`shifts`（登記時會在排班表補登一筆請假，見 `coachLeaveToRoster`）、`change_log`（觸發器）。不需要：薪資、合約、發票、LINE 樣板、排程、通知推送設定、錢包／金流、真實帳密。
**函式／RPC**：`fn_coach_leave_comp`（及其內部用的 `fn_tk_leave_comp_weeks`／`fn_tk_leave_comp_days`）、`fn_table_sigs`、`fn_change_sig`／`fn_change_tick`（快取校驗）、RLS 輔助 `current_staff_role`／`current_employee_id`／`current_member_id`／`is_admin`／`is_staff_desk`／`is_any_staff`。
**RLS 與 GRANT**：上述表照正式的 policy；新建的表照 `docs/migrations/_TEMPLATE_new_table.sql`（建表→RLS→GRANT authenticated／service_role→policy，anon 不給）。
**帳號（合成，要業主核准才建）**：管理員 1、店長（`is_manager=true` 的教練）1、一般教練 2（主責＋代課）、櫃檯 1、會員 2。密碼不經過 Claude。
**前端**：用分支的 `index.html`＋指向測試專案的 `config.js`（只放測試專案的 URL 與 anon key，不進版控）。

⚠ 先講清楚的一點：「主管以上才能登記／復原」目前**只在手機畫面上擋**；後端 RLS 與寫入函式本身沒有分角色。驗收時櫃檯若用桌機或直接呼叫仍寫得進去——這是現況，不是這包改的；要不要在後端也擋，屬權限變更，待業主另外決定。

## 3. 合成情境（同一套假資料，`docs/mobile-leave-approval/fixtures-*.js` 已有離線版）
| # | 情境 | 準備 | 對應離線檔 |
|---|---|---|---|
| S1 | 一般教練課，沒代課 | 會員 A 的教練課票（有到期日），主責教練甲 | `fixtures-ordinary.js` BK-14 |
| S2 | 有代課 | S1＋代課教練乙 | `fixtures-lv-sub.js` |
| S3 | 代課教練查不到 | 代課 id 指向不存在的員工 | `fixtures-lv-sub.js` BK-11 |
| S4 | 已請假、都查得到 | 備註有「（原：私人教練）」、預約上掛票、帳本有該週展延 7 天 | `fixtures-lv-undo-ok.js` |
| S5 | 已請假、備註沒寫原課 | 同 S4 但備註沒有「（原：…）」 | `fixtures-lv-undo.js` |
| S6 | 已請假、帳本沒有展延 | 同 S4 但沒有展延紀錄 | `fixtures-lv-undo-orig.js` |
| S7 | 同週同票兩堂請假 | S4＋同週另一堂同票教練請假 | `fixtures-lv-undo-twoweek.js` |
| S8 | 舊制有退堂 | 帳本有這堂的 refund 與該週展延 | `fixtures-lv-undo-refund.js` |
| S9 | 團課 | 團課有學員；確認團課走整堂取消、不能復原、學員 24 小時規則照舊 | 正式既有 |

## 4. 每一步預期（手機 390 與 375；每步記「預期／實際／前後截圖」）
**登記（店長、管理員）**：課卡→調整課程→指派代課教練→教練請假→確認視窗（原課、主責／代課、堂數先不退、效期 X→X+7）。
- 按「返回」：視窗關，預約、票券、帳本前後相同。
- 按確定：toast「已標記教練請假…」；重新登入讀回：`bookings.status=coach_leave`、`category=自主訓練`、備註多一行「（原：…）」、帳本有該週「教練請假展延 7 天」、票券效期 +7（同週已延過則不再延）；排班表該教練當天多一筆請假時段（不影響薪資）。
- 正常失敗（例如 RPC 拒絕）：toast 顯示原因、預約維持原狀；重複點只執行一次（`onceAct`）。

**復原（店長、管理員）**：課卡→調整課程→取消教練請假（復原）→確認視窗。
- S5、S6（或票查不到）：紅字待核對、提示「先不復原」、灰色虛線「待核對，暫停復原」按不動；按返回，資料不變。
- S4：按確定後讀回 `status=booked`、`category=私人教練`、備註多「復原教練請假（誤按）」、帳本多「教練請假展延已收回」、效期 −7。
- S7：效期那行寫保留不動；復原後效期不變。
- S8：票券剩餘 −1、帳本多 deduct「復原教練請假：扣回 1 堂」。

**櫃檯、一般教練**：登記列「教練請假｜請找主管登記」、復原列「取消教練請假｜請找主管」，皆按不動；其他列（刪除預約等）照舊。

**桌機手機一致**：同一堂在 Work 的桌機 R1 上看到相同的入口、提示與結果（由 Work 對照）。

## 5. 掃尾
- 測試資料全部帶前綴（例：`TST-`），驗完依清單刪除合成預約、票券、帳本、會員、員工與 Auth 帳號；刪前列出筆數給業主確認。
- 不留任何排程、Webhook、外部服務設定；費用面板確認仍為 Free。
- 驗收紀錄（預期／實際／截圖）存回 `docs/mobile-leave-approval/acceptance/`。

## 6. 未驗、未做
真機、真資料、實際寫入與讀回、後端角色限制、桌機 R1 對照、iPad 全流程、LINE 內開啟。
