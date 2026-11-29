# 物件清單：測試庫「原有」vs 本案「新增／改動」（v3.3）

來源：原有＝Codex 2026-11-29 對測試庫 kucvxpjatptfckhlxptj 的唯讀前置診斷（RESULT.md／PREFLIGHT.json）；新增＝本資料夾 SQL 實際內容（由程式從檔案列出）。**全部尚未在任何資料庫執行。** 一律不用 CASCADE。

## A. 原有（測試庫現況；本案不新增、不刪除；只有標「改動」者會被取代並可逐字還原）
| 類別 | 物件 | 本案處置 |
|---|---|---|
| 函式 | `auth.uid()`、`current_employee_id()`、`current_staff_role()`、`is_staff_desk()` 等依賴 | 不動；只在快照／守門中比對本體、owner、ACL、config |
| 函式 | `fn_tk_today()` | 不動（守門比對本體） |
| 函式 | `fn_contracts_delete_cascade()`、`fn_tgr_cancel_cascade()` | 不動（守門比對本體）；本案的取消流程依賴它們掛的觸發器 |
| 函式 | **`fn_grant_request_cancel(text,text)`**（SECURITY DEFINER；原版 md5=3e543e2e…；ACL postgres＋authenticated） | **改動**：本體逐字搬到 `fn_grant_request_cancel_core`，原簽章改為薄包裝（CREATE OR REPLACE，擁有者與 ACL 不變）；回復檔逐字還原並核對 md5。**不刪除** |
| 觸發器 | `trg_contracts_delete_cascade`（contracts）、`trg_tgr_cancel_cascade`、`trg_tgr_delete_cascade`（ticket_grant_requests）、`trg_tk_window_ledger`（ticket_logs） | 不動（守門比對完整定義與啟用狀態） |
| 表／欄 | members、ticket_grant_requests（reviewed_by／reviewed_at／status 等）、ticket_logs、purchases、contracts、bookings、member_tickets… | 不動結構；本案只新增下列 3 欄 |

## B. 本案新增（測試庫現況缺少的相依，暫裝檔 `deps_install_TESTDB.sql`；manifest 標 added／preexisting）
| 物件 | 說明 |
|---|---|
| `members.credit_balance numeric default 0` | 缺 → 暫裝；形狀依前端用法推得，**不保證等於正式庫** |
| `ticket_grant_requests.filled_by text`、`filled_at timestamptz` | 缺 → 暫裝 |
| `member_credits`（表＋RLS＋authenticated／service_role 的 GRANT＋政策） | 缺 → 暫裝 |
| `invoices`（空表 stand-in，欄位取自前端開票寫入的列；RLS＋GRANT＋政策） | 缺 → 暫裝；migration 只檢查它存在、不讀寫。**不是正式發票表，不是正式 schema 相容證明** |
| `_vh_deps_manifest`（暫裝記錄表，只有 postgres 可見） | 暫裝時建立、`deps_cleanup_TESTDB.sql` 最後移除 |
| 正式額度／收款／簽署守衛（`prod_guards_install_TESTDB.sql`，內容逐字取自正式庫）：`trg_tk_quota_guard()`、`fn_installment_collection_guard()`、`fn_installment_signature_guard()` 三個函式＋同名三個觸發器（member_tickets 兩個、contracts 一個）；缺少時才補 `installment_receipts` 表與 `contracts.installment_signs` 欄位（最小形狀，manifest `_vh_guards_manifest` 標 added／preexisting） | 測試庫缺（Codex 正式庫唯讀核對）→ 暫裝；已有且與正式 md5 相同 → preexisting 不動；已有但不同 → 中止不覆蓋。清理檔 `prod_guards_cleanup_TESTDB.sql` 只移除 added。**本機測試用同樣的定義（`prod_guards_exact.sql`），md5 與正式快照逐字相同** |
| 抽獎（`lottery-deps/01_apply_TESTDB.sql`） | 測試庫缺 `fn_lottery_*`／`trg_lottery_gate_*`／`lottery_ops` → 抽獎模組既有檔，原檔複製；回復刻意保留 `lottery_ops` |

## C. 本案新增（折抵券 migration 本身；清理檔 `cleanup_voucher_TESTDB.sql` 在保全式回復後移除其中「資料表／欄位／證據函式」）
- **資料表（6）**：`voucher_holds`、`grant_ops`、`grant_undos`、`grant_invoice_inputs`、`grant_jobs`、`grant_flow_state`（均 RLS＋明確 GRANT＋政策）。
- **既有表新增欄位（3）**：`ticket_grant_requests.flow_ver`、`hold_state`、`signed_snapshot`。
- **函式（42）**：`fn_grant_actor`、`fn_grant_backfill_apply`、`fn_grant_backfill_classify`、`fn_grant_backfill_plan`、`fn_grant_check_payload`、`fn_grant_checkout`、`fn_grant_conflict_resolve`、`fn_grant_evidence_guard`、`fn_grant_flow_set`、`fn_grant_gate`、`fn_grant_guard_msg`、`fn_grant_insert_row`、`fn_grant_job_claim`、`fn_grant_job_finish`、`fn_grant_job_resolve`、`fn_grant_jobs_open`、`fn_grant_log_guard`、`fn_grant_lookup`、`fn_grant_mode`、`fn_grant_op_input`、`fn_grant_op_status`、`fn_grant_orphan_contracts`、`fn_grant_request_cancel`、`fn_grant_request_cancel_core`、`fn_grant_request_put`、`fn_grant_request_set_sign`、`fn_grant_signed_fields`、`fn_grant_undo`、`fn_guard_deletes`、`fn_guard_requests`、`fn_guard_tickets`、`fn_is_rpc_context`、`fn_ticket_issue_from_app`、`fn_ticket_legacy_import`、`fn_ticket_swap`、`fn_voucher_adjust`、`fn_voucher_available`、`fn_voucher_free`、`fn_voucher_holds_guard`、`fn_voucher_invariant`、`fn_voucher_no_change_held`、`fn_voucher_type_of`。
- **觸發器（16）**：`trg_grant_inv_immutable`@grant_invoice_inputs、`trg_grant_inv_notruncate`@grant_invoice_inputs、`trg_grant_log_guard`@ticket_logs、`trg_grant_ops_immutable`@grant_ops、`trg_grant_ops_notruncate`@grant_ops、`trg_grant_undos_immutable`@grant_undos、`trg_grant_undos_notruncate`@grant_undos、`trg_guard_contracts_del`@contracts、`trg_guard_purchases_del`@purchases、`trg_guard_requests`@ticket_grant_requests、`trg_guard_tickets`@member_tickets、`trg_vh_invariant_h`@voucher_holds、`trg_vh_invariant_t`@member_tickets、`trg_vh_no_change_held`@member_tickets、`trg_voucher_holds_guard`@voucher_holds、`trg_voucher_holds_notruncate`@voucher_holds。
- **函式（銜接）**：`fn_grant_request_cancel_core(text,text)`（原本體）、`fn_grant_request_cancel(text,text,text)`（新三參數）。
- **回復檔（保全式）**移除：行為函式與觸發器（含 `fn_voucher_no_change_held`／`trg_vh_no_change_held`），**保留**資料表、欄位、證據觸發器與其函式；`cleanup_voucher_TESTDB.sql` 再移除保留項。

## D. 回復／清理順序（含正式守衛暫裝）
折抵券 `rollback` → `cleanup_voucher_TESTDB.sql` →（抽獎 `03_rollback_TESTDB.sql`）→ `prod_guards_cleanup_TESTDB.sql` → `deps_cleanup_TESTDB.sql` → `baseline_check_TESTDB.sql`。
建議暫裝順序：`deps_install_TESTDB.sql` → `prod_guards_install_TESTDB.sql` →（抽獎 `01_apply_TESTDB.sql`）→ 取「套用前快照」→ 折抵券套用。
