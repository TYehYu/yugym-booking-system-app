-- 只給測試庫：只清本輪 pr7rd-r4-20261221。先跑 preview_cleanup_test.sql 看清單。
-- 只刪本輪清單裡的預約 ID（14 筆占位＋點驗期間新增、由觸發器記下的 ID）和這些 ID 的扣堂紀錄。
-- 票券：現在的值必須＝準備後的值＋本輪扣堂紀錄的增減，且沒有本輪以外的紀錄、其他欄位沒變，才放回準備前的值；對不上就整支停下，什麼都不動。
-- 場地：準備時補的 multi、group，只在沒被改過、也沒有本輪以外的預約用到時才拿掉。
-- 最後拿掉記錄觸發器、標記函式、清理函式和本輪紀錄表。
begin;
select * from public.fn_pr7rd_cleanup(true);
drop trigger trg_pr7rd_capture on public.bookings;
drop function public.fn_pr7rd_capture();
drop function public.fn_pr7rd_marker();
drop function public.fn_pr7rd_cleanup(boolean);
drop table public._vwh_rd_ids;
drop table public._vwh_rd_run;
commit;
select (select string_agg(id||':'||sessions_remaining||':'||coalesce(expire_date::text,'-'),' ') from member_tickets where id in ('TK-19f7aa9231bf8ff','TK-mrudybzs5af0')) 票券,
       (select count(*) from bookings where id like 'zzrd-%') 占位剩下,
       (select string_agg(id,',') from venues) 場地;
