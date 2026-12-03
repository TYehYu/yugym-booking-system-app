# 收款／月報表讀取失敗不冒充零 — 結果（2026-12-03）

實作目錄：`/private/tmp/yugym-mobile-detail-release-20261203`（HEAD f293b95，開工時工作區乾淨）。`~/Projects/yugym-os` 只寫本文件與證據，未動其 index.html。

## 一、接點與狀態方案（實作前）
資料層事實：`dbGetAll` 失敗時**拒絕**（不回空陣列），原本是呼叫端 `.catch(()=>[])` 把失敗變成空資料。

| 狀態 | 今日收款 `finToday` | 月報表 `finMatrix` |
|---|---|---|
| 成功（含空資料） | 不變：0／原空白提示 | 不變 |
| 無完整快取＋任一依賴表失敗 | 以 `Promise.allSettled` 判斷；任一表（purchases／members）失敗 → 只顯示 `ui-note--warn`「資料讀取失敗，暫時無法顯示完整數字」＋「重試」，不畫金額／筆數／空白提示 | 六表任一失敗 → 同樣的失敗卡＋重試，不畫表格 |
| 有完整舊快取、背景核對失敗 | （無快取路徑，不適用） | 保留舊數字，頂端加「目前為快取資料，最新狀態尚未確認」＋重試；背景失敗不重繪、不覆寫 |
| 重試 | 按鈕停用＋忙碌旗標，連點不重入；成功即重繪（提示自然消失） | 同左；忙碌中不重複插入警示 |
| 晚到結果 | 世代計數＋host 身分＋頁籤檢查，不符丟棄 | 世代計數＋host 身分＋月份＋頁面檢查，不符丟棄 |

不改 `dbGetAll`／快取紀元／簽章／RLS／寫入；樣式沿用 `ui-note`／`ui-note--warn`、`btn btn-ghost btn-sm`。範圍外（只記錄）：今日收款頁籤同畫面的 `anaToday` 亦以 `.catch(()=>[])` 取 purchases，失敗時「今日營收」會顯示 0，屬另一支報表，本包不動。

## 二、最終改動（隔離 checkout，僅 `index.html`，+56／−8）
- 版本 261203.2233 → **261203.2305**（[index.html:16133](/private/tmp/yugym-mobile-detail-release-20261203/index.html)）。來源 SHA-256 `7337ef653bff00e69d49ca86315bc7586dd5510546243414e0b10795e3460fb6`；工作區僅此一檔修改，未 commit。
- 新增 `finReadFailHTML`（L79885，`ui-note ui-note--warn`＋`btn btn-ghost btn-sm` 重試鈕）、`finTodayRetry`（L79892）、`fmRetry`（L79898），兩個固定文案常數。
- `_fmRevalidate`（L79905）：改 `Promise.allSettled`；任一表失敗 → 不重繪、不覆寫舊數字，若仍在同頁／同月份就在 `#fin-body` 頂端插一則「目前為快取資料，最新狀態尚未確認」＋重試（`#fm-unconf`，已存在就不重複插）；成功路徑與原邏輯相同。
- `finMatrix`（L79931）：讀取世代 `_fmGen`；無完整快取路徑改 `allSettled`，晚到時比對 host 身分／月份／頁面，丟棄過期結果；任一表失敗 → 只畫失敗卡＋重試（`#fm-fail`）。有完整快取路徑僅由 `_fmRevalidate` 補警示。
- `finToday`（L80241）：世代 `_finTodayGen`；`allSettled`；host 身分／頁籤檢查；任一表（purchases／members）失敗 → 失敗卡＋重試，不畫金額／筆數／空白提示。
- 沒有觸及：`dbGetAll`、快取紀元、簽章、RLS、寫入、計算／口徑／欄位／排序、課卡、完整明細、`anaToday`。差異全文：[evidence/finance-read-failure-20261203/finance-read-failure.diff](evidence/finance-read-failure-20261203/finance-read-failure.diff)。

## 三、驗證與證據
測試來源：[run.js／t.js](evidence/finance-read-failure-20261203/)。方法：從**隔離 checkout 的 index.html（及 `git show HEAD`＝舊版）原文**抽出 `finToday`／`finMatrix`／`_fmRevalidate`（與新增 helper），以 Node `vm` 執行；`dbGetAll`／`dbPeek`／DOM 為合成邊界（讀取失敗＝拒絕，與真實 `dbGetAll` 行為一致），其餘 helper 為決定性替身。**這是函式層驗證，不是瀏覽器、RLS 或真實後端故障。**

| 項目 | 結果 |
|---|---|
| 測試腳本 | **29 通過／0 失敗**；腳本讀取路徑已確認是隔離 checkout（另以 `git show HEAD` 取舊版對照） |
| syntaxtest／csssyntaxtest（路徑改指隔離 checkout，未改測試檔） | 9／0、7／0 |
| `finToday` 正常有資料／成功空資料 | 新舊輸出**逐字相同**（金額、筆數、表格、空白提示） |
| `finToday` purchases／members／全部拒絕 | 舊版仍畫統計或空白提示（缺陷確認）；新版只有失敗卡＋重試，無統計／空白提示／0 元 |
| `finMatrix` 成功（空） | 新舊輸出逐字相同 |
| `finMatrix` 六張依賴表各自拒絕＋全部拒絕 | 舊版照畫；新版僅失敗卡（無「整理中」殘留、無表格） |
| 快取＋背景失敗 | 舊畫面保留並標「尚未確認」＋重試；舊版完全無提示（缺陷確認）；重複核對只留一則；背景成功無警示；月份已不符不插 |
| 重試重入 | 連點三次只發一輪讀取（今日 2 表／月報 6 表），按鈕停用；成功後失敗卡消失、內容恢復 |
| 晚到結果 | host 已換、頁籤已切走、月份已換 → 皆不寫入、不覆蓋新畫面 |
| 版面（合成頁，用隔離 checkout 完整 `<style>`；長文案警示＋快取警示） | 320／375／1024／1440 皆無橫向溢出，警示與重試鈕在框內，下方原內容照常（320：警示高 89、鈕 31px；375：55；1024：55；1440：55） |

## 四、待驗與限制
- **真實登入頁**（owner／櫃檯）：未做；本機瀏覽器無登入、依指示不請業主重登、不讀憑證。待驗：正常今日收款／月報表視覺不變、導覽入口不被遮、課卡常用按鈕與完整明細仍在（本包未碰這些碼）。
- **真實後端故障**：未製造（不撤權、不改資料）；失敗皆為合成拒絕，不能冒充真實 RLS／網路故障。
- 320px 重試鈕高約 31px（沿用標準 `btn-sm`，未特別放大）。
- 月報表有完整快取時，只有「背景核對」會顯示警示；若快取尚未過期（fresh）則不核對也不警示，屬既有 SWR 設計。
- 部分表成功的月報背景核對：不重繪（保守），警示請使用者重試。
- **範圍外（未動）**：今日收款頁籤下方的 `anaToday` 仍用 `.catch(()=>[])` 讀 purchases／bookings，失敗時「今日營收／今日課程」會顯示 0，與本包失敗卡同畫面並存；建議另開小包處理。
- 下一步：Work 複核差異後再安排上線；上線後在真實頁以正常資料確認今日收款與月報表輸出不變。

沒有 commit、push、部署；原目錄 index.html、分支、WIP 未動；合成頁伺服器已關閉、視窗尺寸已復原。

## 五、Work 獨立複核：尚未通過（先補同一工作包）

本輪只讀差異、重跑29項並新增函式層缺口探測；沒有改程式、DB或版本、沒有commit／push／部署。

| 編號 | 嚴重度 | 精確位置（2305工作樹） | 確認問題 | 最小修正 |
|---|---|---|---|---|
| F1 | 中 | index.html:L79787、L79421–L79425 | finance今日頁依序執行finToday與anaToday，後者仍吞bookings／purchases錯誤，故同一頁上方失敗、下方仍顯示零營收／零課程。不是可直接排到下一包的獨立畫面 | 把同頁摘要的成功／失敗狀態一起納入；可針對finance呼叫選用嚴格模式，其他analytics呼叫若要改須列明。成功輸出與公式保持逐字相同；重試涵蓋兩區，不能只有上方恢復 |
| F2 | 中 | index.html:L79905–L79920 | _fmRevalidate只看目前頁面與月份，再找當下fin-body，沒有綁開始時host或讀取世代。同月離開再回來，新host仍會被舊失敗任務插入警示 | 綁開始時host與世代，成功／失敗都重驗，僅更新自己的畫面；若舊全域busy擋住新畫面的必要核對，妥善安排當前畫面的一輪核對，不以舊請求當新頁結果 |
| F3 | 低 | index.html:L79885–L79888 | 重試鈕沿用btn-sm，合成實測320px只有31px高，低於本UI規格44px觸控高度 | 只調新失敗卡按鈕至少44px，沿用新版變數，不改全域btn-sm |

### 新增證據

原run.js重跑29／0。另以同一t.js抽出的真正_fmRevalidate，讓讀取以延遲Promise真實reject；請求期間把fin-body替換為同月份的新host並寫入NEW SUCCESSFUL VIEW。結果舊失敗警示被插進新host，確認F2。

探測：[work-background-repro.js](evidence/finance-read-failure-20261203/work-background-repro.js)。它是修補前缺口探測，印出late background changed replacement host:true；不是正向通過驗收。第一次以resolve({__fail:true})構造時，stub會把Promise回傳值當成功，沒有觸發拒絕；改用真正reject後才採為證據。修補後正式回歸應斷言新host逐字不變。

### 測試需補強

- 原run.js有一條「警示只插一則」斷言實際執行(()=>{_fmRevalidate(...);return true})()，是占位斷言；其後雖另有實際數量檢查，仍應移除或改成await後驗，不能以它增加通過項數。
- t.js的未知符號Proxy會回傳空函式，容易掩蓋漏載helper；必要helper明確提供，未知依賴應失敗，不要重造業務計算。
- 月報目前只做正常空資料新舊逐字比較，新增至少一組正常非零收款／教練／票券／預約的代表性向量，證明成功報表保留。
- 補「上方finToday＋下方anaToday」同頁測試，purchases／bookings／members各自失敗時不得在失敗依賴的摘要顯示假零；正常成功與真正空資料保持舊輸出。
- 補背景晚到host／世代、背景成功且筆數相同後提示的恢復、有快取時按重試的請求與警示生命週期；不能只測無快取重試。

### Claude 續作指令（不另開包）

沿用目前隔離checkout與全部未提交修改，先修F1～F3及上述必要回歸，再跑受影響語法／CSS。不要reset至HEAD丟掉2305改動，不擴到anaMonth或其他財務公式、不改資料層／DB／權限／快取策略，不重跑503。記錄修補後確切行號與最終測試數，交Work做真實登入正常頁查閱；沒有真實後端故障注入仍標合成。不要commit、push或部署。

## 六、F1～F3 修補與補強回歸（Claude，261203.2350）

隔離 checkout 仍只改 `index.html`（累計相對 HEAD f293b95 的差異：[finance-read-failure-2350.diff](evidence/finance-read-failure-20261203/finance-read-failure-2350.diff)）；未 commit／push／部署，未動 DB、金額公式、`dbGetAll`、快取策略。版本 261203.2305 → **261203.2350**；SHA-256 `51949f0d750d20fdc720c7857746a5344cc31065e449ff25c761fe36ffb2e104`。

### 修補與行號
| 編號 | 修補 | 位置 |
|---|---|---|
| F1 | `anaToday(opts)` 新增 `strict` 模式：`allSettled`、讀取世代＋host＋頁籤檢查，bookings／purchases 任一失敗 → 失敗卡＋重試（不畫 0 堂／0 元）。**只有財務今日頁路由帶 strict**；分析頁 `if(_anaTab==='today') await anaToday();` 不帶，輸出與舊版逐字相同。`finTodayRetry` 改為上下兩區一起重試（`finToday()` 後接 `anaToday({strict:true})`）。 | [index.html:79421](/private/tmp/yugym-mobile-detail-release-20261203/index.html)、路由 L79800、`finTodayRetry` L79905 |
| F2 | `_fmRevalidate`（L79923）綁「開始時 host＋讀取世代」；已有一輪在跑時把**目前畫面**排成下一輪（只留最新一筆），不以舊請求當新頁結果。實際核對拆到 `_fmRevalidateRun`（L79935）：回來後先驗 host／世代／月份／頁面，不符整個作廢；失敗 → 只在自己的 host 插一則（已存在不重複）；**成功 → 清掉先前的「尚未確認」**；筆數有變才重繪。 | L79923–79955 |
| F3 | 新失敗卡重試鈕加 `min-height/min-width:var(--ui-h,44px)`（僅該按鈕 inline，不改全域 `btn-sm`）。 | `finReadFailHTML` L79898 |

### 測試補強（[t2.js／run2.js](evidence/finance-read-failure-20261203/)）
- `t2.js`：依名稱**惰性載入隔離 checkout 的真實函式與依賴**（`bkPocket`、`tkClass5`、`lpStats` 等皆為原文），**未知符號一律丟 ReferenceError**；只替換 DOM 外殼、`dbGetAll`（失敗＝真實 reject）／`dbPeek`、`TODAY`／`CUR_PAGE`／`_finTab`。舊版對照取 `git show HEAD`。已移除占位斷言。
- **43 通過／0 失敗**（`run2.js`）。涵蓋：
  - 今日頁「上方 finToday＋下方 anaToday」：正常非零／真正空資料新舊逐字相同；purchases／bookings／members 各自失敗時，失敗依賴的區塊只有失敗卡、無假零，不依賴的區塊維持真實數字（舊版缺陷已確認）；兩區同時失敗後重試：連點三次只發 4 次讀取、成功後**兩區都恢復**；anaToday 晚到（host 換／頁籤切）不寫入；分析頁呼叫不變；路由原始碼斷言。
  - 月報：**代表性非零向量**（教練課預約＋團課＋收款＋新約票券＋教練）新舊逐字相同、真正空資料相同；六表各自拒絕僅失敗卡；無快取重試（連點只一輪）。
  - 背景核對：失敗標示且重複核對只留一則；**成功且筆數相同 → 警示清除**；有快取時按重試（連點三次）警示仍只有一則、請求有界、成功後清除；**F2 晚到 host**：延遲 reject 期間把同月 host 換成 `NEW SUCCESSFUL VIEW`，新 host 逐字不變；舊核對進行中新畫面排隊，第二輪失敗只標在新畫面。
- **有辨識力證明（變異測試，各自移除一處修補後測試必紅）**：去掉 `_valid()` 檢查 → F2 與月份不符 2 項失敗；去掉「成功清警示」→ 1 項；拿掉 `strict` 路由 → 原始碼斷言失敗；去掉 44px 宣告 → 失敗；去掉排隊 → F2 排隊項失敗。
- 靜態：syntaxtest 9／0、csssyntaxtest 7／0（路徑改指隔離 checkout，未改測試檔）。
- 版面（合成頁、隔離 checkout 完整 `<style>`、兩則警示＋下方原內容）：320／375／1024／1440 皆無橫向溢出、重試鈕在框內；**按鈕實測 44×51px（320 寬高 44）**，警示高度 102／68／68／68。

### 仍為合成／待驗
- 所有失敗為合成拒絕，非真實後端／RLS 故障；Node `vm` 函式層驗證，非瀏覽器整頁流程。
- 真實登入頁（owner／櫃檯）正常今日收款＋營運摘要、月報表視覺與輸出不變、導覽入口未被遮：**待 Work 以既有測試登入唯讀查閱**（本機瀏覽器無登入，未請業主重登、未讀憑證）。
- 同一頁在今日收款兩區失敗時會有兩張失敗卡（各自重試，皆走同一輪重試）；是否合併為一張屬產品取捨，本包未擴。
- 月報表部分表成功的背景核對仍採保守：不重繪、提示重試。

## 七、Work 複核與正常頁真實登入驗收（261203.2351）

F1～F3 修補後 43 項回歸通過。另實證一項重試切頁競態：finTodayRetry 等待上區完成後，可能把下區摘要寫進新分析頁。2351 補上頁面、頁籤與上下區 host 身分檢查，strict anaToday 與 finToday 回應也檢查財務頁。未動金額公式、dbGetAll 或快取策略。

- work-retry-navigation.js：兩個舊版反例（切頁／更換 host）皆可重現，新版都保留新畫面且不啟動 bookings 第二階段讀取。歷史反例輸入是本機 /private/tmp/yugym-finance-2350-before-work.html，未納入版本庫；腳本因此不是獨立可攜的歷史重現包。
- 2351 定向回歸 43／0、JavaScript 語法 9／0、CSS 7／0。
- 測試庫既有 owner1 真實登入，未讀憑證或修改資料。今日收款與下方營運摘要正常顯示成功空資料；月報表既有側欄入口正常，2026/07 非零月合計顯示教練課 21、團課 2、營業額 15,100，無失敗警示。這是正常讀取驗收，不是數字與資料庫的獨立對帳。
- 經營報表未出現在新版主側欄，為驗證既有 finance 頁，在同源臨時測試 HTML 增加明確標示的「驗收用：經營報表」按鈕，呼叫既有 navTo；不納入候選 index。這不能當成正常導覽已找到 finance 入口的證據。月報表使用原有入口。
- 截圖：work-today-real-2351.jpg、work-month-real-2351.jpg；完整候選差異 finance-read-failure-2351.diff。
- 真實 RLS／網路故障、櫃檯正常頁未補驗；失敗與競態仍以合成函式測試為證據。不擴大其他報表或樣式。

尚未 commit、push 或部署。下一步：複核最終差異並依既有發布流程打包；廣泛美化暫緩，後續優先整理各房間的功能缺口。

候選 SHA-256：`5ea7ff21b0d1a5c5e377182d0c6a5e778115821dd85e82baf9a0fcaf2b7667c6`。

### 收尾補充

重試切頁反例已改存三個舊函式於 `retry-navigation-before-2351.json`，測試由候選來源替換舊函式重建反例，不再依賴 `/private/tmp` 的歷史整頁。舊版正常輸出對照固定使用 f293b95，避免提交後把候選當成舊版。兩個反例重新通過；上節臨時檔限制已解除。
