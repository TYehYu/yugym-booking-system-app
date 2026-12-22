# 手機三端新版示範（2026-12-21）

全部假資料，不連資料庫，不會發佈到正式站（GitHub Pages 只發佈 workflow 裡列的檔案）。

- `member.html`：會員端
- `coach.html`：教練端（優化後）
- `admin.html`：管理端（優化後），右上角可切業主／店長／櫃檯
- `compare/index.html`：三端優化前後對照，左右兩邊按同一個頁面按鈕會一起跳

本機開法：在這個資料夾跑 `python3 -m http.server`，瀏覽器開 `http://localhost:8000/compare/`，用手機寬度（375–430px）看。

改動清單在 `docs/mobile-v2/CHANGE_LIST.md`。
