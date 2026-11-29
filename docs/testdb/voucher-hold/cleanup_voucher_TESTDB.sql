-- ═══ 折抵券 migration「精確清理」（測試庫專用；在保全式回復 20261128_..._rollback.sql 之後執行）═══ 尚未執行。
-- 回復檔刻意保留資料表、欄位、證據保護觸發器；測試庫驗收完要回到基準時才用本檔移除「本案新增」的這些東西。
-- 只移除本案新增物件（見 OBJECT_MANIFEST.md 的「新增」欄）；不用 CASCADE；任何一步因相依失敗就整支回滾。
-- 有資料需明確確認：set yugym.vh_confirm_drop_data = '1'（證據表是測試資料，丟棄前請已保存需要的紀錄）。
begin;
do $g$
declare v_n bigint;
begin
  if (select system_identifier::text from pg_control_system()) is distinct from '7662742571317219726' or current_database() <> 'postgres' then
    raise exception 'TARGET.GUARD 這支檔案只能在 測試庫 kucvxpjatptfckhlxptj 執行，已中止，沒有任何變更';
  end if;
  if to_regprocedure('public.fn_grant_checkout(text,text,jsonb)') is not null or to_regprocedure('public.fn_grant_request_cancel_core(text,text)') is not null
     or exists (select 1 from pg_trigger where tgname in ('trg_guard_requests','trg_guard_tickets','trg_vh_invariant_t','trg_vh_invariant_h','trg_vh_no_change_held') and not tgisinternal) then
    raise exception 'CLEAN 行為物件還在：請先執行保全式回復檔（20261128_voucher_hold_checkout_rollback.sql），中止';
  end if;
  if coalesce((select mode from public.grant_flow_state where id = 1), 'legacy') <> 'legacy' then raise exception 'CLEAN 模式不是 legacy，中止'; end if;
  if coalesce(current_setting('yugym.vh_confirm_drop_data', true),'') <> '1' then
    select (select count(*) from public.voucher_holds) + (select count(*) from public.grant_ops) + (select count(*) from public.grant_undos)
         + (select count(*) from public.grant_invoice_inputs) + (select count(*) from public.grant_jobs) into v_n;
    if v_n > 0 then raise exception 'CLEAN 新表內共有 % 筆資料；確認要丟棄請先 set yugym.vh_confirm_drop_data = ''1''', v_n; end if;
  end if;
end $g$;
-- 證據保護觸發器要連同表一起拿掉（表被 drop 時其上的觸發器自動消失）；ticket_logs 上的 trg_grant_log_guard 是掛在既有表，要明確 drop
drop trigger if exists trg_grant_log_guard on public.ticket_logs;
drop table public.grant_jobs;
drop table public.grant_invoice_inputs;
drop table public.grant_undos;
drop table public.voucher_holds;
drop table public.grant_ops;
drop table public.grant_flow_state;
drop function public.fn_grant_evidence_guard();
drop function public.fn_voucher_holds_guard();
drop function public.fn_grant_log_guard();
alter table public.ticket_grant_requests drop column flow_ver;
alter table public.ticket_grant_requests drop column hold_state;
alter table public.ticket_grant_requests drop column signed_snapshot;
commit;
