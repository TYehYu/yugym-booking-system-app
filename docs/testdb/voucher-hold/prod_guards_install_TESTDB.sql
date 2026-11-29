-- ═══ 測試庫暫裝：正式庫的分期額度／收款／簽署守衛（精確版本）═══ 目標：測試庫 kucvxpjatptfckhlxptj（sysid 7662742571317219726）。尚未執行。
-- 為什麼：Codex 前置診斷＋正式庫唯讀核對（2026-11-29）：正式庫有 trg_tk_quota_guard／trg_installment_collection_guard／trg_installment_signature_guard，測試庫沒有；
--   折抵券的退回與換票必須在「有這三個守衛」的環境驗收。函式本體逐字取自正式庫，md5 與正式快照相同（本機核對見 tests ⑰）。
-- 規則：已存在且與正式 md5 相同 → 記 preexisting、不動；已存在但不同 → 整支中止（不覆蓋）；不存在才建立並記 added。清理檔只移除 added。
-- 相依：current_member_id() 必須已存在（沒有就中止，不自己捏造）；installment_receipts 表與 contracts.installment_signs 欄位缺少時才以最小形狀補（記 added）——
--   形狀由守衛本體推得（installment_receipts: id,ticket_id,terms jsonb），**不保證等於正式庫**。
begin;
do $g$
begin
  if (select system_identifier::text from pg_control_system()) is distinct from '7662742571317219726' or current_database() <> 'postgres' then
    raise exception 'TARGET.GUARD 這支檔案只能在 測試庫 kucvxpjatptfckhlxptj 執行（叢集識別不符），已中止，沒有任何變更'; end if;
  if to_regclass('public._vh_guards_manifest') is not null then raise exception 'GUARDS 已安裝過；要重裝請先執行 prod_guards_cleanup_TESTDB.sql'; end if;
  if to_regprocedure('public.current_member_id()') is null then raise exception 'GUARDS 前置缺 current_member_id()，中止（不自行建立）'; end if;
  if to_regclass('public.member_tickets') is null or to_regclass('public.contracts') is null then raise exception 'GUARDS 前置缺 member_tickets／contracts，中止'; end if;
end $g$;
create table public._vh_guards_manifest (obj text primary key, action text not null check (action in ('added','preexisting')), at timestamptz not null default now());
revoke all on public._vh_guards_manifest from public, anon, authenticated, service_role;
alter table public._vh_guards_manifest enable row level security;
do $s$
begin
  if exists (select 1 from information_schema.columns where table_schema='public' and table_name='contracts' and column_name='installment_signs') then
    insert into public._vh_guards_manifest(obj,action) values ('column:contracts.installment_signs','preexisting');
  else alter table public.contracts add column installment_signs jsonb; insert into public._vh_guards_manifest(obj,action) values ('column:contracts.installment_signs','added'); end if;
  if to_regclass('public.installment_receipts') is not null then insert into public._vh_guards_manifest(obj,action) values ('table:installment_receipts','preexisting');
  else
    create table public.installment_receipts (id text primary key, ticket_id text, terms jsonb);
    alter table public.installment_receipts enable row level security;
    grant select, insert, update, delete on public.installment_receipts to authenticated;
    grant select, insert, update, delete on public.installment_receipts to service_role;
    create policy installment_receipts_desk_all on public.installment_receipts for all to authenticated using (is_staff_desk()) with check (is_staff_desk());
    insert into public._vh_guards_manifest(obj,action) values ('table:installment_receipts','added');
  end if;
end $s$;
do $f$
declare v_oid oid := to_regprocedure('public.trg_tk_quota_guard()');
begin
  if v_oid is not null then
    if md5(pg_get_functiondef(v_oid)) <> 'bab780b2faa21f17b2a01b4060b99b4f' then raise exception 'GUARDS 既有 trg_tk_quota_guard() 與正式版本不同（md5=%），中止、不覆蓋', md5(pg_get_functiondef(v_oid)); end if;
    insert into public._vh_guards_manifest(obj,action) values ('function:trg_tk_quota_guard()','preexisting');
  else
    execute $inst$CREATE OR REPLACE FUNCTION public.trg_tk_quota_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_used_new integer; v_used_old integer;
begin
  if new.unlocked_sessions is null or coalesce(new.sessions_total, 0) <= 0 then return new; end if;
  if new.unlocked_sessions >= new.sessions_total then return new; end if;          -- 完整開通：沒有額度概念
  v_used_new := new.sessions_total - coalesce(new.sessions_remaining, 0);
  v_used_old := coalesce(old.sessions_total, new.sessions_total) - coalesce(old.sessions_remaining, 0);
  if v_used_new > v_used_old and v_used_new > new.unlocked_sessions then
    raise exception 'TICKET.INSTALLMENT_LOCKED'
      using errcode = 'P0001',
            detail = format('used=%s unlocked=%s', v_used_new, new.unlocked_sessions),
            hint = '分期票只能使用已開通的堂數；請先完成下一期付款開通，再預約或扣課';
  end if;
  return new;
end
$function$$inst$;
    if md5(pg_get_functiondef(to_regprocedure('public.trg_tk_quota_guard()'))) <> 'bab780b2faa21f17b2a01b4060b99b4f' then raise exception 'GUARDS 建立後 trg_tk_quota_guard() 與正式 md5 不符，中止'; end if;
    insert into public._vh_guards_manifest(obj,action) values ('function:trg_tk_quota_guard()','added');
  end if;
end $f$;
do $f$
declare v_oid oid := to_regprocedure('public.fn_installment_collection_guard()');
begin
  if v_oid is not null then
    if md5(pg_get_functiondef(v_oid)) <> '22445d161632225ad719bcd3eca8e4ac' then raise exception 'GUARDS 既有 fn_installment_collection_guard() 與正式版本不同（md5=%），中止、不覆蓋', md5(pg_get_functiondef(v_oid)); end if;
    insert into public._vh_guards_manifest(obj,action) values ('function:fn_installment_collection_guard()','preexisting');
  else
    execute $inst$CREATE OR REPLACE FUNCTION public.fn_installment_collection_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare r installment_receipts%rowtype;
begin
 if jsonb_typeof(old.installment)='object' and coalesce(new.unlocked_sessions,0)>coalesce(old.unlocked_sessions,0) then
  select * into r from installment_receipts where id=new.installment->>'collection_receipt' and ticket_id=old.id;
  if not found or (r.terms->>'unlocked_before')::integer is distinct from coalesce(old.unlocked_sessions,0)
   or (r.terms->>'sessions')::integer is distinct from new.unlocked_sessions-coalesce(old.unlocked_sessions,0)
   or (r.terms->>'amount_paid_before')::numeric is distinct from coalesce(old.amount_paid,0)
   or (r.terms->>'amount')::numeric is distinct from coalesce(new.amount_paid,0)-coalesce(old.amount_paid,0)
  then raise exception 'INSTALLMENT.COLLECTION_REQUIRED'; end if;
 end if;
 return new;
end $function$$inst$;
    if md5(pg_get_functiondef(to_regprocedure('public.fn_installment_collection_guard()'))) <> '22445d161632225ad719bcd3eca8e4ac' then raise exception 'GUARDS 建立後 fn_installment_collection_guard() 與正式 md5 不符，中止'; end if;
    insert into public._vh_guards_manifest(obj,action) values ('function:fn_installment_collection_guard()','added');
  end if;
end $f$;
do $f$
declare v_oid oid := to_regprocedure('public.fn_installment_signature_guard()');
begin
  if v_oid is not null then
    if md5(pg_get_functiondef(v_oid)) <> 'd48cd5da5086a6c5b20d32f7ab46f934' then raise exception 'GUARDS 既有 fn_installment_signature_guard() 與正式版本不同（md5=%），中止、不覆蓋', md5(pg_get_functiondef(v_oid)); end if;
    insert into public._vh_guards_manifest(obj,action) values ('function:fn_installment_signature_guard()','preexisting');
  else
    execute $inst$CREATE OR REPLACE FUNCTION public.fn_installment_signature_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare oldentry jsonb; newentry jsonb;
begin
 for oldentry in select value from jsonb_array_elements(coalesce(old.installment_signs,'[]')) where coalesce(value->>'signature','')<>'' loop
  if not coalesce(new.installment_signs,'[]') @> jsonb_build_array(oldentry) then raise exception 'INSTALLMENT.SIGNED_IMMUTABLE'; end if;
 end loop;
 for newentry in select value from jsonb_array_elements(coalesce(new.installment_signs,'[]')) where value->>'request_id' is not null and coalesce(value->>'signature','')<>'' loop
  if coalesce(old.installment_signs,'[]') @> jsonb_build_array(newentry) then continue; end if;
  select value into oldentry from jsonb_array_elements(coalesce(old.installment_signs,'[]')) where value->>'request_id'=newentry->>'request_id';
  if oldentry is null or current_member_id() is distinct from old.member_id
   or current_setting('app.ic_member_sign',true) is distinct from newentry->>'request_id'
   or (oldentry - 'signature' - 'signed_at') is distinct from (newentry - 'signature' - 'signed_at')
  then raise exception 'INSTALLMENT.MEMBER_SIGNATURE_REQUIRED'; end if;
 end loop;
 return new;
end $function$$inst$;
    if md5(pg_get_functiondef(to_regprocedure('public.fn_installment_signature_guard()'))) <> 'd48cd5da5086a6c5b20d32f7ab46f934' then raise exception 'GUARDS 建立後 fn_installment_signature_guard() 與正式 md5 不符，中止'; end if;
    insert into public._vh_guards_manifest(obj,action) values ('function:fn_installment_signature_guard()','added');
  end if;
end $f$;
do $t$
declare v_oid oid := (select g.oid from pg_trigger g where g.tgname='trg_tk_quota_guard' and g.tgrelid='public.member_tickets'::regclass and not g.tgisinternal);
begin
  if v_oid is not null then
    if md5(pg_get_triggerdef(v_oid)) <> '8e51f22a936f6c7abfcb8f1a94f3b7d3' then raise exception 'GUARDS 既有觸發器 trg_tk_quota_guard 與正式定義不同，中止、不覆蓋'; end if;
    insert into public._vh_guards_manifest(obj,action) values ('trigger:trg_tk_quota_guard','preexisting');
  else
    execute $inst$CREATE TRIGGER trg_tk_quota_guard BEFORE UPDATE OF sessions_remaining, sessions_total, unlocked_sessions ON public.member_tickets FOR EACH ROW EXECUTE FUNCTION trg_tk_quota_guard()$inst$;
    if md5(pg_get_triggerdef((select g.oid from pg_trigger g where g.tgname='trg_tk_quota_guard' and g.tgrelid='public.member_tickets'::regclass))) <> '8e51f22a936f6c7abfcb8f1a94f3b7d3' then raise exception 'GUARDS 建立後觸發器 trg_tk_quota_guard 與正式 md5 不符，中止'; end if;
    insert into public._vh_guards_manifest(obj,action) values ('trigger:trg_tk_quota_guard','added');
  end if;
end $t$;
do $t$
declare v_oid oid := (select g.oid from pg_trigger g where g.tgname='trg_installment_collection_guard' and g.tgrelid='public.member_tickets'::regclass and not g.tgisinternal);
begin
  if v_oid is not null then
    if md5(pg_get_triggerdef(v_oid)) <> '4471a56c70ec5e6c4cab14c78bb8c3e0' then raise exception 'GUARDS 既有觸發器 trg_installment_collection_guard 與正式定義不同，中止、不覆蓋'; end if;
    insert into public._vh_guards_manifest(obj,action) values ('trigger:trg_installment_collection_guard','preexisting');
  else
    execute $inst$CREATE TRIGGER trg_installment_collection_guard BEFORE UPDATE ON public.member_tickets FOR EACH ROW EXECUTE FUNCTION fn_installment_collection_guard()$inst$;
    if md5(pg_get_triggerdef((select g.oid from pg_trigger g where g.tgname='trg_installment_collection_guard' and g.tgrelid='public.member_tickets'::regclass))) <> '4471a56c70ec5e6c4cab14c78bb8c3e0' then raise exception 'GUARDS 建立後觸發器 trg_installment_collection_guard 與正式 md5 不符，中止'; end if;
    insert into public._vh_guards_manifest(obj,action) values ('trigger:trg_installment_collection_guard','added');
  end if;
end $t$;
do $t$
declare v_oid oid := (select g.oid from pg_trigger g where g.tgname='trg_installment_signature_guard' and g.tgrelid='public.contracts'::regclass and not g.tgisinternal);
begin
  if v_oid is not null then
    if md5(pg_get_triggerdef(v_oid)) <> '7dcf2feb6ebe46c6d7f411d8969a7ac9' then raise exception 'GUARDS 既有觸發器 trg_installment_signature_guard 與正式定義不同，中止、不覆蓋'; end if;
    insert into public._vh_guards_manifest(obj,action) values ('trigger:trg_installment_signature_guard','preexisting');
  else
    execute $inst$CREATE TRIGGER trg_installment_signature_guard BEFORE UPDATE ON public.contracts FOR EACH ROW EXECUTE FUNCTION fn_installment_signature_guard()$inst$;
    if md5(pg_get_triggerdef((select g.oid from pg_trigger g where g.tgname='trg_installment_signature_guard' and g.tgrelid='public.contracts'::regclass))) <> '7dcf2feb6ebe46c6d7f411d8969a7ac9' then raise exception 'GUARDS 建立後觸發器 trg_installment_signature_guard 與正式 md5 不符，中止'; end if;
    insert into public._vh_guards_manifest(obj,action) values ('trigger:trg_installment_signature_guard','added');
  end if;
end $t$;
commit;
