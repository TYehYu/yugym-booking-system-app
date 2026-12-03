# 首次正式發布與停損（2026-12-03）

## 發布前條件
- manifest 精確 SHA 對應 release.sql，已通過本機空基底安裝、整體回滾、故障回滾、代表性鏈50項、非測試前綴納管／on排班／月度確認與STOPLOSS16項。
- 實際正式門牌：rlpiomzplckzqnqrvrwc / 7637215626725903220 / postgres。19舊函式、原業務列hash、既有欄位與觸發器經唯讀比對；任何漂移中止，不自動刷新基準。
- 補入新 source_snapshot 欄位；正式既有三個 NOT NULL、shifts三個額外欄位保留原樣，不回寫測試庫的寬鬆結構。

## 順序與進行中交易
1. 在正式庫獨立交易核門牌／19函式，精確撤銷舊 settle／adjust／correct 三RPC的 authenticated EXECUTE，保存伺服器停止時間。這是維護屏障，不是回滾資料。
2. 唯讀檢查停止時間之前的 API 交易已結束。舊呼叫可能完成一次；若舊資料hash變動，發布檔會拒絕，需保留證據重新審查，不能更新hash硬套。若不能證明drain，停在維護關閉狀態。
3. 同SHA release.sql 單交易安裝，表鎖5秒／整體90秒；核對新表29、函式116、舊三表保留、新source_snapshot、API ACL／RLS、原業務hash不變、mode off、owner空。失敗整筆回滾，舊三RPC仍關閉，不自動恢復。
4. 獨立受控交易依正式唯讀唯一Auth映射設定兩位owner與非僱傭排除標記、業主已決三項政策（test_fixture=false）。Auth UID只留私有操作證據，不提交公開repo。不修改員工role、employment_type、薪資或到職日。
5. 每位員工依私有名單原row_hash，先明確scope_add，再真正B3；逐人提交、記錄completed／失敗與四維audit。未知legacy保存原數字與未知來源，不清零、不當新額度。兩owner不初始化本人特休。沒有completed仍禁止金融入口，失效納管禁止特休異動。
6. 每位已納管員工resync到noop、audit四維ok、precision ok，檢查原員工／排班hash未變，才切on。仍有未確認舊排班、缺到職日或legacy來源未證實者，只阻擋相關案件，不批次確認、不補造同意。
7. 使用隔離發布checkout，由最新origin/master只帶本次index、整合SQL／runbook／必要定向測試；config/PWA與其他未提交內容不帶入。兩前端旗標在DB就緒後一併啟用，更新版號，重跑受影響定向UI／語法／diff checks，再commit/push。
8. Pages成功後核對版本／成品hash、正式唯讀入口；記錄正式metadata／mode／ACL。實際員工選擇、老闆月度確認、核准與發放由人明確操作，不因部署自動發生。

## 停損與復原
- 前端問題可停入口；DB停止金融寫入：先精確撤銷本批公開寫入RPC的authenticated執行權；進行中交易可按已接受授權完成一次，記錄並對帳，不能宣稱立刻取消所有交易。
- mode off停止同步與金融，仍保留封帳／已確認列保護；普通排班依既有規則繼續，off期間帳本可能落後。
- 不DROP表、不刪歷史、不還原有缺口的舊結算公式或守門函式。不以摘hook解除已確認列保護。
- 恢復前唯讀查明差異；只對明確名單回shadow、逐人resync到第二次noop、四維audit與precision通過，再由受控操作設on。ACL僅恢復與已釘住post基準相符的函式；函式或資料不符不GRANT。
- INIT_RUN_UNRESOLVED／INIT_SOURCE_MISSING：保持該員工阻擋。先查失敗run及來源；不得刪失敗歷史、偽造completed或停用trigger修資料。此首發不提供自動復原RPC；需要追加式resolution機制時另立明確修復案，不在本次擴建。
- 資料庫提交結果未知：先唯讀比對物件／函式SHA與mode；不得盲目重跑安裝。狀態與證據未確認前保持PENDING_CLOSED。

## 未決路徑
cash↔carry與carry數量更正拒絕；未知10h／12h來源、MANGO僱傭終止與法律處理、缺到職日維持待查。更正差額只記帳、人工依薪資流程通知發放，不新增付款系統。真實日期限制仍依既有補驗接受事項記錄，不把SYNTH稱為真實年末。
