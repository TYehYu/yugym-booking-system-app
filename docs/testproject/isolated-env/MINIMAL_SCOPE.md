# 最小必要結構與相依（2026-12-22，離線整理，未連正式庫）

## 結論
- **要帶的**：正式庫 7 個應用 schema（public、hr08、hr08_priv、invlite、room_prep_v2、staff_line_rev、yugym_group_cutover）的**結構**＋自訂角色。也就是 `supabase db dump` 的 `--role-only` 與預設結構兩份檔。**一列資料都不帶。**
- **不帶的**：所有資料列、`auth.users`、Storage 檔案與 bucket、Vault 金鑰、排程工作（cron.job）、Edge Functions、LINE／發票／付款設定。
- **先不開的擴充**：`pg_cron`、`pg_net`。匯入若因為缺 `cron`／`net` schema 失敗（整份會自動退回），才列為待批准事項，不自己開。
- **為什麼不能再切更小**：五角色手機流程直接用到的表與函式列在下面，但它們背後還有觸發器、RLS 輔助函式、其他 schema 的相依，只有正式庫才看得出來（這輪不連正式庫）。只帶一部分，會在點驗時才冒出「找不到函式」。完整結構檔匯入後，用 `5_fingerprint_readonly.sql` 和正式庫基準數字逐項比對，才算「和正式庫一樣」。
- **共用測試專案不能當底**：12/22 只讀查過 `yugym-sprint3-test`，它少了手機流程會呼叫的 6 個函式（`hr08_my_status`、`fn_desk_cancel_booking`、`fn_member_names`、`fn_coach_directory`、`fn_partner_names`、`fn_mobile_change_alert`），也沒有 hr08 等 schema。所以結構一定要從正式庫匯出。

## 五角色手機流程實際用到的（假資料離線網頁記錄，點驗版 v261222.1950；12/23 接正式 47d6402 後 v261223.0028 沒有新增讀寫的表）
方法：用整合點驗版開五個角色，走過 CHECKLIST 的頁面與彈窗，記下前端讀了哪些表、呼叫了哪些函式。

| 角色 | 讀取的表／檢視 | 呼叫的函式 |
|---|---|---|
| 管理員 | attendance, bookings, contracts, employees, member_link_requests, member_tickets, members, punch_requests, purchase_applications, purchases, salary_templates, shifts, ticket_grant_requests, ticket_logs, ticket_types, venues | fn_table_sigs, hr08_my_status |
| 主管 | attendance, attendance_presence, bookings, duty_slots, employees, employees_public, member_link_requests, member_tickets, members, notifications, purchase_applications, purchases, salary_templates, shifts, ticket_types, training_logs, venues | fn_member_names, fn_table_sigs, hr08_my_status |
| 櫃檯 | attendance, bookings, contracts, course_plans, employees, employees_public, member_link_requests, member_tickets, members, purchase_applications, purchases, salary_templates, ticket_grant_requests, ticket_logs, ticket_types, venues | fn_table_sigs, hr08_my_status |
| 教練 | attendance, bookings, employees, employees_public, member_tickets, members, notifications, punch_requests, salary_templates, shifts, ticket_types, training_logs, venues | fn_member_names, fn_table_sigs, hr08_my_status |
| 會員 | bookings, contracts, employees, employees_public, member_tickets, members, notifications, salary_templates, ticket_logs, ticket_types, training_logs, venues | fn_coach_directory, fn_partner_names, fn_table_sigs |

點驗中的寫入（程式碼查到的路徑）：
| 動作 | 寫到哪裡 |
|---|---|
| 主管新增／修改排班 | `shifts`（觸發器含特休帳戶，所以本次不排特休）；值班改 `duty_slots` |
| 櫃檯取消預約 | `fn_desk_cancel_booking` |
| 教練簽到 | `fn_checkin_booking` |
| 會員自助預約 | `fn_member_self_book` |
| 假資料本身 | `2_seed_isolated.sql` 另外寫 `ticket_logs`（每筆有票的預約一筆 deduct −1，對齊「預約時扣堂」） |
| 變動提醒 | `fn_mobile_change_alert`（寫站內通知；正式庫 12/22 只讀查過，資料庫函式不對外連線） |

注意：各角色前端都會讀 `salary_templates`，那張表存的是共用設定（例如排班快捷），不是個人薪資，讀到不算外洩。個人金額是否外洩，看 CHECKLIST C 段「任何頁面都沒有別人的金額」與 B4 權限逐物件對照。

## 一定會失敗、但點驗不碰的功能
沒有部署 Edge Functions，所以這些按了會失敗：建立／重設員工帳號（create-staff-account）、LINE 會員登入（line-member-auth）、開發票（ecpay-invoice）、LINE 休館通知（line-closeday）。頭像沒有 Storage bucket，只會顯示預設圖。天氣、外部字型在離線網頁被擋，屬正常。
