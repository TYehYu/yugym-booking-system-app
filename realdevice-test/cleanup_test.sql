-- 只給測試庫：只清本輪 pr7rd-r4-20261221。先跑 preview_cleanup_test.sql 看清單。
-- 只刪可清理清單裡的確切 ID（14 筆占位、用 approve_test.sql 核准的），而且現在整列和扣堂紀錄都要和快照一模一樣；刪扣堂紀錄用快照裡的紀錄 ID。
-- 待核對清單裡沒核准的預約、和本輪無關的預約和它們的扣堂紀錄都不碰。開始前先鎖住清單、扣堂紀錄、兩張票和清單裡的預約，再逐筆和快照比對；
-- 占位的日期、時段、台號或任何欄位被改過、被刪過，核准的預約之後被改期或多扣一堂，都會整支停下，什麼都不動。
-- 票券：現在的值必須＝準備後的值＋快照扣堂紀錄的增減，且沒有本輪以外的紀錄、其他欄位沒變，才放回準備前的值；對不上就整支停下，什麼都不動。
-- 場地：準備時補的 multi、group，只在沒被改過、也沒有本輪以外的預約用到時才拿掉。
-- 最後拿掉記錄觸發器、標記函式、清理函式和本輪紀錄表。
begin;
select * from public.fn_pr7rd_cleanup(true);
drop trigger trg_pr7rd_capture on public.bookings;
drop function public.fn_pr7rd_capture();
drop function public.fn_pr7rd_marker();
drop function public.fn_pr7rd_cleanup(boolean, text);
drop function public.fn_pr7rd_approve(text[], text);
drop function public.fn_pr7rd_recheck(text, text);
drop function public.fn_pr7rd_logs(text);
drop table public._vwh_rd_candidates;
drop table public._vwh_rd_ids;
drop table public._vwh_rd_run;
commit;
select (select string_agg(id||':'||sessions_remaining||':'||coalesce(expire_date::text,'-'),' ') from member_tickets where id in ('TK-19f7aa9231bf8ff','TK-mrudybzs5af0')) 票券,
       (select count(*) from bookings where id like 'zzrd-%') 占位剩下,
       (select string_agg(id,',') from venues) 場地;
