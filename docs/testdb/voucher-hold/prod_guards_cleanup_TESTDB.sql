-- ═══ 測試庫：移除「prod_guards_install_TESTDB.sql 當輪新增」的守衛與相依（preexisting 一律不動）═══ 尚未執行。不用 CASCADE。
-- 順序：先回復折抵券（rollback → cleanup_voucher）再執行本檔；最後 deps_cleanup_TESTDB.sql。
begin;
do $g$
declare r record;
begin
  if (select system_identifier::text from pg_control_system()) is distinct from '7662742571317219726' or current_database() <> 'postgres' then
    raise exception 'TARGET.GUARD 這支檔案只能在 測試庫 kucvxpjatptfckhlxptj 執行，已中止，沒有任何變更'; end if;
  if to_regclass('public._vh_guards_manifest') is null then raise exception 'GUARDS.CLEAN 找不到 manifest（沒裝過或已清理），中止'; end if;
  if coalesce(current_setting('yugym.vh_confirm_drop_data', true),'') <> '1'
     and exists (select 1 from _vh_guards_manifest where obj='table:installment_receipts' and action='added') and (select count(*) from public.installment_receipts) > 0 then
    raise exception 'GUARDS.CLEAN installment_receipts（暫裝）內有資料；確認要丟棄請先 set yugym.vh_confirm_drop_data = ''1'''; end if;
  for r in select obj from _vh_guards_manifest where action = 'added' order by case split_part(obj,':',1) when 'trigger' then 1 when 'function' then 2 when 'table' then 3 else 4 end, obj loop
    case r.obj
      when 'trigger:trg_tk_quota_guard' then drop trigger trg_tk_quota_guard on public.member_tickets;
      when 'trigger:trg_installment_collection_guard' then drop trigger trg_installment_collection_guard on public.member_tickets;
      when 'trigger:trg_installment_signature_guard' then drop trigger trg_installment_signature_guard on public.contracts;
      when 'function:trg_tk_quota_guard()' then drop function public.trg_tk_quota_guard();
      when 'function:fn_installment_collection_guard()' then drop function public.fn_installment_collection_guard();
      when 'function:fn_installment_signature_guard()' then drop function public.fn_installment_signature_guard();
      when 'table:installment_receipts' then drop table public.installment_receipts;
      when 'column:contracts.installment_signs' then alter table public.contracts drop column installment_signs;
      else raise exception 'GUARDS.CLEAN 未知項目 %，中止', r.obj;
    end case;
  end loop;
  drop table public._vh_guards_manifest;
end $g$;
commit;
