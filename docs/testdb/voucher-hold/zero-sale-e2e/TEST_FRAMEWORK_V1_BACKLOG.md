# YUGYM TEST FRAMEWORK V1（待辦；業主 2026-12-04 同意，列為 0 元修正結案後的獨立任務；目前不實作）
保留既有成果作為起點（不重構、不搬移）：
- 私人 PostgreSQL 隔離驗證工具：`zero-sale-e2e/zero_sale_e2e_localpg.js`（一次性實例、僅 Unix socket、`listen_addresses=''`）
- S0/S1/S2 快照與比對：`s0_full_catalog_snapshot.sql`、`snapshot_compare.js`（＋自測）
- 資料庫身分守門：sysid 釘選（`env_pins.json`）、`gen_seal_guarded.js`、各 SQL 的 TARGET.GUARD
- 合成資料與變異測試：`zero_sale_e2e_TESTDB.sql`、`seal_drift_TESTDB.sql`、M0／M1／M2 變異
- 瀏覽器隔離驗證方法：記憶體內覆蓋讀取＋fetch／XHR 與 app 層零寫入攔截（見 `docs/functional-audit/zero-sale-20261203/review-ui-evidence/EVIDENCE.md`）
- 測試證據與環境限制：`evidence/`、README 的環境差異清單
後續規劃項目（尚未開始）：共用工具抽出、測試分級、測試庫使用權鎖（避免多任務同時動測試庫，如 D4B 的狀況）、統一報告格式。
