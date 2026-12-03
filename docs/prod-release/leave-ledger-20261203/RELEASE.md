# 特休來源帳本正式發布 261203.1125

狀態：資料庫與前端均已正式上線，版本261203.1125。日期2026-12-03。

## 範圍與結果
- 29張新增表、116個最終函式、舊三張證據表保留，新增source_snapshot。正式原14位員工、658筆排班及原時數指紋不變。
- 核准人與本人資格分離：兩位已確認非僱傭的老闆可核准他人，本人排除；不改原職務／薪資／employment_type／到職日。
- 業主明確授權七位依指定順序逐人初始化。7筆completed、5來源、12筆預留分錄；沒有consume、調整、結算、更正或員工選擇。未知舊來源保留，相關案件維持阻擋，不清零、不推定合法權利。
- 政策正式第1版：整月結束後核對、一般管理員可預備與標爭議、快照24h；確認／解除／沖銷限老闆。mode on，兩前端旗標啟用。
- 新UI分來源、預留、已確認使用；大字金額／增綠減紅，預覽→獨立核准→執行分開。本人通知已讀不等於同意或付款；未知請求只能原碼原內容重送。

## 驗證
- 測試庫真實Auth／HTTP：調整、同處置時薪更正、通知本人隔離與已讀；月度逐列確認與中途重載原請求恢復。最後恢復案例是中斷前零提交、原碼恢復恰一次，不冒稱網路層丟包或精確PID併發。
- 全新私人Unix socket本機基底：最終單交易安裝／完整回滾／故障回滾、錯門牌拒絕、結構等價、代表性鏈50項、真實形狀ID納管／on排班／月度確認／停損16項、首次零餘額分類7項及反事實控制。
- 以較寬預設權限作本機負向條件；最終檔明確重設API ACL，不繼承意外權限。既有正式差異（較嚴NOT NULL及額外排班欄位）保留。
- 發布前定向UI 21+17+14共52項，inline語法／slim自驗及diff checks通過。沒有重跑503或其他已通過整包。
- 正式先停三舊金融RPC並排空舊交易，再安裝與後驗；116函式本體／角色及32表RLS／API權限核對相符。所有對外definer函式都有固定search_path；RLS無policy是刻意RPC-only、原既存警示不在本次擴修。

## 可追溯檔案
- release_v1_applied.sql與manifest_v1_applied.json：正式實際首次套用，原檔保留。
- zero_init_fix.sql：逐人守門抓到首次零餘額被誤歸noop；該交易完整回滾後，只修B3分類。不是補造completed紀錄，沒有權限或時數放寬。
- release.sql與manifest.json：已折入上述修補的全新安裝最終形態；不是在已安裝正式庫重跑的腳本。
- RUNBOOK.md：停寫／drain／安裝／啟用／停損與復原。私有人事名單、UID及原始證據不提交。

## 版本指紋
- index.html SHA256：ed37d3cac474616cac9ffe89fe860d1fd96b02d14406f9a0f12a824b58549cc9
- Pages精簡成品預期SHA256：28e2e28e4eaec6fef206da03d57eb68b55744c09b6a73b7fe45cc115b9b39525

## 仍保留的限制
未知結轉來源、原僱傭關係法律處理、缺到職日與離職算式維持待查；只阻擋相關案件。cash↔carry及carry數量更正拒絕。更正差額只記帳，仍依人工薪資流程發放。真實年末日期案例沿原明確接受的補驗限制，SYNTH不稱真實年末。

## Production verification (2026-12-03)

三段工程結案，正式版 **261203.1125**。應用 `7063220`、Pages `47064090617` 成功；正式HTTP200與精簡成品SHA256 `28e2e28e4eaec6fef206da03d57eb68b55744c09b6a73b7fe45cc115b9b39525` 精確相符。正式員工登入頁載入無console error；未輸入正式密碼或以正式帳號做業務操作。

Mode: on. Final counts (no employee identities):

```json
{
  "audit": 0,
  "scope": 7,
  "ledger": 12,
  "owners": 2,
  "shifts": 658,
  "choices": 0,
  "consume": 0,
  "sources": 5,
  "failures": 0,
  "completed": 7,
  "employees": 14,
  "corrections": 0,
  "settlements": 0
}
```

All seven managed/precision/audit checks passed; original employee and shift hashes unchanged. Final 116 function bodies/roles and 32 table RLS/API privileges match the tested v2 reference. PostgREST schema reloaded; new inbox RPC exists and anonymous access is denied with 42501.
