-- 只給測試庫、只讀：列出 cleanup_test.sql 會刪哪些預約 ID、哪些扣堂紀錄、票券要放回什麼值、場地拿不拿掉。
-- 「重查不過，停」（和快照不一樣）、「票券對不上，停」或「場地對不上，停」出現時，cleanup_test.sql 會整支停下、什麼都不動。
-- 「不動（不在本輪清單）」是 12/29 上不屬於本輪的預約，清理不會碰。
select * from public.fn_pr7rd_cleanup(false);
