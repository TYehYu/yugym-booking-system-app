-- 退回 release.sql。確認單本身（leave_choice_cases／events）完全不受影響。
-- 發送紀錄會跟著表一起刪掉；要留的話先把表匯出。
begin;
drop function if exists public.fn_leave_choice_line_finish(uuid,text,integer);
drop function if exists public.fn_leave_choice_line_payload(uuid);
drop function if exists public.fn_leave_choice_line_claim(text,integer);
drop function if exists public.fn_leave_choice_line_status(integer);
drop function if exists public.fn_leave_choice_line_text(text,integer,text);
drop table if exists public.leave_choice_line_sends;
commit;
