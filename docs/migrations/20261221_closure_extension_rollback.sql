/* 店休與展延 rollback（2026-12-21）
   ⚠ 只拆掉這支 migration 建的東西。已經寫進 member_tickets.expire_date 的展延不會自動還原：
     要還原請先用 closure_extensions 的 from_date 逐張改回，再跑這支（見 docs/closure-extension/README.md）。 */
drop function if exists public.fn_closure_op_result(uuid);
drop function if exists public.fn_closure_confirm(text,text,uuid);
drop function if exists public.fn_closure_preview(text);
drop function if exists public.fn_closure_cancel(text);
drop function if exists public.fn_closure_save(text,text,text,date,date,text);
drop function if exists public.fn_closure_list();
drop function if exists public.fn_closure_hash(text);
drop function if exists public.fn_closure_candidates(date,date);
drop function if exists public.fn_closure_tw_today();
drop table if exists public.closure_ops;
drop table if exists public.closure_extensions;
drop table if exists public.closure_periods;
drop function if exists public.fn_closure_can_manage();
