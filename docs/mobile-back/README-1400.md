# 返回鍵候選：改接正式 1400（9004a78）

- 分支 `claude/mobile-back-batch2-1400`，候選 v261225.1815；內容除版號外同 `claude/mobile-back-batch2` a87266c（業主定案：首頁按返回出提示，2 秒內再按才離開；其他頁照實際走過的頁面返回；有視窗先關最上層）。
- 證據 `shots-1400/`（舊＝正式 1400、新＝候選，Chromium 390×844、Android UA）：
  - 正常入口：四種身分換分頁後返回（`m-*-A`）、教練／主管課卡返回（`m-*-C`）、櫃檯課卡返回（`C_櫃檯課卡按返回-*`）、首頁返回兩次（`m-*-D`）。
  - 確認視窗：教練取消預約確認窗開著按返回（`K1_*`）→ 視窗關閉、預約不變。
  - 送出中：確認窗按「確定取消」送出中按返回（`K2_*`）→ 視窗留著、提示處理中，送完接著出現後續問題。
  - 取消等待：首頁提示期間換分頁 → 提示收起、不離開；2 秒後再按 → 重新出提示（只測候選，正式版第一下就離開）。
- 正式 1400 同樣操作：每一項按返回都直接離開 App（about:blank）。
- 回退：`git diff 9004a78 -- index.html` 反套，得 blob f3fb7ebc。
- 未驗：Android Chrome／LINE、iPhone Safari／LINE、iPad 真機；剛開 App 一下都沒點就按返回仍直接離開（已知限制）。

## 剛開 App、一下都沒點就按返回（Dot 12/25 13:06 查可行性）
- 結論：**這是瀏覽器本身的保護規則，不是候選版漏做**。網頁在使用者還沒點過畫面之前加進去的歷史紀錄，瀏覽器按返回時會直接跳過，以防網頁把人困住。
  - Chrome／Android：Chromium「history manipulation intervention」官方說明——沒有使用者操作就推入的歷史，返回鍵會略過。https://chromium.googlesource.com/chromium/src/+/127.0.6533.99/docs/history_manipulation_intervention.md
  - iPhone Safari／WKWebView（iOS 版 LINE 內建瀏覽器屬此類）：WebKit 也有「忽略沒有使用者操作就由 JS 加入的歷史」的改動。https://bugs.webkit.org/show_bug.cgi?id=233876
- 本機自動化（Chromium 無頭）按返回是程式觸發，不吃這條規則，所以**合成測試證明不了、也推翻不了**，只能真機看。
- 處理：照舊不強攔、不改流程；候選在使用者第一次點按後才放護欄。真機驗收清單第 8 項保留（Android Chrome、Android LINE、iPhone Safari、iPhone LINE 各記一次實際結果）。Android LINE 內建瀏覽器是否套用同一規則要看 LINE 怎麼接返回鍵，未確認。
