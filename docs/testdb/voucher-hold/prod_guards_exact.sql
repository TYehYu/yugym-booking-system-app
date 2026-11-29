-- ═══ 正式庫「分期額度／收款／簽署」守衛的精確定義（逐字，來源：Codex 2026-11-29 對正式庫 rlpiomzplckzqnqrvrwc 的唯讀取得 FUNCTIONS.json／QUOTA_TRIGGERS.json／SNAPSHOT.json）═══
-- 用途：① 本機測試以「正式實際定義」跑折抵券 migration 與退回／換票（不是自己寫的簡化版）② 測試庫缺這三個守衛（Codex 前置診斷），
--   共存驗收前以 prod_guards_install_TESTDB.sql（同樣的定義，另有目標守門與 manifest）暫裝、結束後精確清理。
-- 函式本體逐字不改；本機以 md5(pg_get_functiondef) 對照正式快照的 def_md5（tests/voucherholdpgtest.js ⑰ 每次核對）。
-- 觸發器：trg_tk_quota_guard、trg_installment_collection_guard 取自正式 pg_get_triggerdef；trg_installment_signature_guard 正式快照只有 md5，
--   本檔的定義是推得的，已用 pg_get_triggerdef 的 md5 與正式值 7dcf2feb… 核對相符（⑰ 每次再核對）。

CREATE OR REPLACE FUNCTION public.trg_tk_quota_guard()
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
$function$;

CREATE OR REPLACE FUNCTION public.fn_installment_collection_guard()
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
end $function$;

CREATE OR REPLACE FUNCTION public.fn_installment_signature_guard()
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
end $function$;

CREATE TRIGGER trg_tk_quota_guard BEFORE UPDATE OF sessions_remaining, sessions_total, unlocked_sessions ON public.member_tickets FOR EACH ROW EXECUTE FUNCTION trg_tk_quota_guard();
CREATE TRIGGER trg_installment_collection_guard BEFORE UPDATE ON public.member_tickets FOR EACH ROW EXECUTE FUNCTION fn_installment_collection_guard();
CREATE TRIGGER trg_installment_signature_guard BEFORE UPDATE ON public.contracts FOR EACH ROW EXECUTE FUNCTION fn_installment_signature_guard();
