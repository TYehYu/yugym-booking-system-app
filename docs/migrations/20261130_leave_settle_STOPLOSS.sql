-- ═══ 特休結算：停損（預設回復）═══ 尚未在任何資料庫執行。
-- 作用：停止「結算」「手動調整」與「誤結算更正」入口；**保留**所有證據（leave_settlements 全部資料與新增欄位、leave_account_audit、leave_settlement_corrections）、
--   證據保護觸發器、leave_settlements 的寫入收回、employees 的 al_* 守衛、特休排班封存守衛。
-- ⚠ 這不是「恢復舊版兩段式寫入」。舊流程在正式庫本來就寫不進（結算表缺前端寫入的欄位），且非原子；
--   任何「回到舊行為」都需另案、明確授權，本檔不提供。
-- 重新啟用：對 authenticated 重新 grant execute（見檔尾註解）。
begin;
revoke execute on function public.fn_leave_settle(text,text,integer,text,numeric,text,jsonb) from authenticated;
revoke execute on function public.fn_leave_adjust(text,text,numeric,numeric,jsonb,integer) from authenticated;
revoke execute on function public.fn_leave_correct(text,text,text,numeric,text,jsonb) from authenticated;
commit;
-- 重新啟用：
--   grant execute on function public.fn_leave_settle(text,text,integer,text,numeric,text,jsonb) to authenticated;
--   grant execute on function public.fn_leave_adjust(text,text,numeric,numeric,jsonb,integer) to authenticated;
--   grant execute on function public.fn_leave_correct(text,text,text,numeric,text,jsonb) to authenticated;
