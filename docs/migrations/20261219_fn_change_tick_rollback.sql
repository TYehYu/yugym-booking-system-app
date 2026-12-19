-- 還原：移除輕量變動檢查函式。新版 index.html 找不到它時會自動退回舊做法，不會壞掉。
drop function if exists public.fn_change_tick();
