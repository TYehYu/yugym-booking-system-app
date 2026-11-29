-- ═══ 測試庫相依結構「精確清理」（只移除 deps_install_TESTDB.sql 標記為 added 的項目；preexisting 一律不動）═══ 尚未執行。
-- 順序：先回復並清理折抵券（rollback → cleanup_voucher_TESTDB.sql）、（若裝過）抽獎回復，最後才執行本檔。
-- 不用 CASCADE（有任何相依物件會直接失敗而不是連帶刪除）；有資料時需明確確認：set yugym.vh_confirm_drop_data = '1'。
begin;
do $g$
declare r record; v_n bigint;
begin
  if (select system_identifier::text from pg_control_system()) is distinct from '7662742571317219726' or current_database() <> 'postgres' then
    raise exception 'TARGET.GUARD 這支檔案只能在 測試庫 kucvxpjatptfckhlxptj 執行，已中止，沒有任何變更';
  end if;
  if to_regclass('public._vh_deps_manifest') is null then raise exception 'DEPS.CLEAN 找不到 _vh_deps_manifest（沒裝過或已清理），中止'; end if;
  if to_regprocedure('public.fn_grant_checkout(text,text,jsonb)') is not null or to_regclass('public.grant_flow_state') is not null then
    raise exception 'DEPS.CLEAN 折抵券物件還在（請先執行回復檔與 cleanup_voucher_TESTDB.sql），中止';
  end if;
  if coalesce(current_setting('yugym.vh_confirm_drop_data', true),'') <> '1' then
    if exists (select 1 from _vh_deps_manifest where obj='table:member_credits' and action='added') then
      select count(*) into v_n from public.member_credits; if v_n > 0 then raise exception 'DEPS.CLEAN member_credits 內有 % 筆資料；確認要丟棄請先 set yugym.vh_confirm_drop_data = ''1''', v_n; end if; end if;
    if exists (select 1 from _vh_deps_manifest where obj='table:invoices' and action='added') then
      select count(*) into v_n from public.invoices; if v_n > 0 then raise exception 'DEPS.CLEAN invoices（stand-in）內有 % 筆資料；確認要丟棄請先 set yugym.vh_confirm_drop_data = ''1''', v_n; end if; end if;
    if exists (select 1 from _vh_deps_manifest where obj='column:members.credit_balance' and action='added') then
      select count(*) into v_n from public.members where credit_balance is distinct from 0 and credit_balance is not null; if v_n > 0 then raise exception 'DEPS.CLEAN members.credit_balance 有 % 筆非 0 資料；確認要丟棄請先 set yugym.vh_confirm_drop_data = ''1''', v_n; end if; end if;
    if exists (select 1 from _vh_deps_manifest where obj in ('column:ticket_grant_requests.filled_by','column:ticket_grant_requests.filled_at') and action='added') then
      select count(*) into v_n from public.ticket_grant_requests where filled_by is not null or filled_at is not null; if v_n > 0 then raise exception 'DEPS.CLEAN ticket_grant_requests.filled_* 有 % 筆資料；確認要丟棄請先 set yugym.vh_confirm_drop_data = ''1''', v_n; end if; end if;
  end if;
  for r in select obj from _vh_deps_manifest where action = 'added' order by obj loop
    if r.obj = 'table:member_credits' then drop table public.member_credits;
    elsif r.obj = 'table:invoices' then drop table public.invoices;
    elsif r.obj = 'column:members.credit_balance' then alter table public.members drop column credit_balance;
    elsif r.obj = 'column:ticket_grant_requests.filled_by' then alter table public.ticket_grant_requests drop column filled_by;
    elsif r.obj = 'column:ticket_grant_requests.filled_at' then alter table public.ticket_grant_requests drop column filled_at;
    else raise exception 'DEPS.CLEAN 未知項目 %，中止', r.obj; end if;
  end loop;
  drop table public._vh_deps_manifest;
end $g$;
commit;
