# R3-B 呼叫端與未完成項目

狀態：PARTIAL／不可發布。本輪開始五小時13%、每週2%；最近收尾前五小時21%、每週3%。預算五小時+10pp、每週+3pp，保留收尾額度，不擴大剩餘遷移。

## 已移轉前端返回參數
- ashSeatAct → groupToggleLeave/_groupToggleLeave、groupCancelSeat/_groupCancelSeat、toggleGroupAttend/_toggleGroupAttend。
- 名額取消確認沿既有_gcsCtx加uiReturn，doGroupCancelSeat/_doGroupCancelSeatRpc讀取；不更動原ctxId/rev/RPC。
- ashFamAsk → openBkFamChange → ashFamConfirm → setBkFamUser。
- ashTkFamAsk → ashTkFamPick → ashTkFamConfirm → ashTkFamSet。
- ashMemNoteAsk/Save、ashBkNoteAsk/Save、ashSeatNoteAsk/Save。
- evoAttBtn的ashSeatAct分支在bkAttGate前捕捉返回資訊；不改資格檢查結果。
- openBookingDetail新增明確ui參數；無參數仍為原正常明細／舊相容路徑。

## 共用實作
ashReturnBegin/Get/End以操作key獨立保存，不按booking_id共用一格；ashReturnUI使用函式區域閉包，不暫換全域變數。開窗、關窗與navTo需驗有效來源；未收到有效返回資訊不退回完整明細。沿用快取寫入、原業務提示、原交易與onceAct識別。
檢查身分、頁面、週起點、視窗偏移、日數及手機布局；切卡／離頁、登出／預覽角色切換使已納管返回失效。這不是完整瀏覽器生命週期驗收。

## 必須補完，不能結案
1. 原ashBackArm/Take/_ashBack/_ashBusy尚保留供未遷移路徑使用；混合新舊流程仍可能重現跨卡問題，不能宣稱共用缺陷全部封閉。
2. 轉正（含holdSettle中繼）、調課、場地（含vcReopen及同行選擇）、補簽尚未完整傳遞獨立返回。不能只把這些舊登記刪除，以免破壞合法返回。
3. 過期與取消、同頁其他日期模式、身份切換後成功／失敗提示的資訊隔離與結果保留，尚需完整實作／定向斷言；目前返回不開舊卡的斷言不等於所有提示皆安全。
4. 取消名額、備註、兩個使用人視窗的HTML事件傳遞與中繼返回尚缺完整行為測試；僅通過語法檢查不能替代。
5. 原bkpaneltest含舊全域設計斷言，尚未改寫／執行；不得稱所有相關既有測試通過。未重跑86支歷史套件。
6. 尚缺B失敗/A成功的雙向案例、取消確認及返回、門檻檢查晚到、展開回傳期間換人、重畫DOM、全部角色與版面完整矩陣。

## 本輪實得證據
新定向套件12/12，實際擷取候選函式。R3-01/02=A/B兩種完成順序；03/04=A失敗兩種順序；05=同卡不同操作；06=關閉後晚到仍寫入；07=切身分不返回；08=頁面/週/日數/偏移改變；09=失效handle不開明細；10=無handle正常明細；11=舊操作不關B視窗；12=只清自己。成功寫入及失敗提示有明確斷言。
八段script解析；sb.rpc表達式序列與0556e51完全相同。不代表所有業務函式／瀏覽器已驗收。

## 回復
本機回復點：backup/d06-r3-b-0556e51 → 0556e5120b9d4f89d0c44f77991fc0e8df46aa0d。
未發布，無資料庫變更。若需撤回本輪候選，在確認工作樹乾淨後revert本輪commit；勿reset其他工作、勿回沖交易、勿動正式386e771。此處只提供方式，未執行撤回。
