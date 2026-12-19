-- 輕量變動檢查：只看變動日誌（change_log）有沒有新增或清除，不掃描任何營業資料表。
-- 33 張表的新增／修改／刪除都會由觸發器寫進 change_log，所以這個值沒變＝這 33 張表都沒變。
-- 只新增一支函式，不改任何既有東西。直接整段執行即可。
create or replace function public.fn_change_tick()
returns text
language plpgsql
security definer
set search_path = pg_catalog, pg_temp
as $$
begin
  perform hr08.work_gate();
  return (select count(*)::text || ':' || coalesce(sum(seq), 0)::text from public.change_log);
end $$;
revoke execute on function public.fn_change_tick() from public, anon;
grant execute on function public.fn_change_tick() to authenticated;
