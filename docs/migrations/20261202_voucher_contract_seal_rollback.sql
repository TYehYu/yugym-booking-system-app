-- 20261202_voucher_contract_seal.sql 的回復檔：還原三個函式到套用前的本體、移除守衛觸發器、新函式與 content_rev 欄位（欄位只是版本計數器，不含業務資料）。
-- 先決：回復前須先把前端退回 261129.2230 之前（新前端會呼叫已移除的 fn_grant_request_sign_set）。
begin;
set local lock_timeout = '10s';
drop trigger if exists trg_contract_seal_ins on public.contracts;
drop function if exists public.fn_contract_insert_guard();
drop trigger if exists trg_contract_seal on public.contracts;
drop function if exists public.fn_contract_seal_guard();
alter table public.contracts drop column if exists content_rev;   -- 一併移除：新前端只在讀得到 content_rev 時才送 p_rev，欄位不在就退回二參數呼叫，會員簽名不會因回復而失敗
drop function if exists public.fn_grant_request_sign_set(text,text,text,text,text,text,numeric,integer);
-- 二參數先還原成原本體（不再呼叫三參數），再移除三參數
create or replace function public.fn_member_sign_contract(p_contract_id text, p_signature text)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'pg_temp'
as $function$
DECLARE c contracts%ROWTYPE;
BEGIN
  SELECT * INTO c FROM contracts WHERE id=p_contract_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok',false,'error_code','CONTRACT.NOT_FOUND'); END IF;
  IF current_member_id() IS NULL OR c.member_id <> current_member_id() THEN
    RETURN jsonb_build_object('ok',false,'error_code','AUTH.FORBIDDEN');
  END IF;
  IF c.signed_at IS NOT NULL THEN RETURN jsonb_build_object('ok',true,'already',true); END IF;
  IF p_signature IS NULL OR length(p_signature) < 200 THEN
    RETURN jsonb_build_object('ok',false,'error_code','SIGNATURE.INVALID');
  END IF;
  UPDATE contracts SET signature=p_signature, signed_at=now() WHERE id=c.id;
  RETURN jsonb_build_object('ok',true,'contract_id',c.id);
EXCEPTION WHEN OTHERS THEN RETURN jsonb_build_object('ok',false,'error_code',SQLERRM);
END $function$;
drop function if exists public.fn_member_sign_contract(text,text,integer);

-- 還原 fn_grant_request_set_sign 為 20261128 原版（md5 0fa62e1730a2303ce21eb89fb2f2d490）
create or replace function public.fn_grant_request_set_sign(p_request text, p_kind text, p_note text)
returns jsonb
language plpgsql security definer set search_path to 'public','pg_temp' as $f$
declare r public.ticket_grant_requests%rowtype; c public.contracts%rowtype;
begin
  perform public.fn_grant_actor(false);
  perform public.fn_grant_gate(false);
  if p_kind not in ('undecided','remote','paper','electronic') then raise exception 'GRANT.BAD_ARGS 簽署方式不正確'; end if;
  select * into r from ticket_grant_requests where id = p_request;
  if not found then raise exception 'GRANT.NO_REQUEST 找不到這筆待結帳單'; end if;
  if r.contract_id is not null then perform 1 from contracts where id = r.contract_id for update; end if;
  select * into r from ticket_grant_requests where id = p_request for update;
  if r.status <> 'pending' then raise exception 'GRANT.NOT_PENDING 這筆已處理過（狀態：%）', r.status; end if;
  if p_kind <> 'undecided' then
    if r.payload is null then raise exception 'GRANT.BAD_ARGS 這筆沒有結帳內容，不能送簽'; end if;
    perform public.fn_grant_check_payload(r.payload);
    update ticket_grant_requests set sign_type = p_kind, note = p_note,
           signed_snapshot = public.fn_grant_signed_fields(r.payload) where id = p_request;   -- 送簽＝鎖定簽署條件
  else
    if r.contract_id is not null then
      select * into c from contracts where id = r.contract_id;
      if found and to_jsonb(c)->>'signature' is not null then
        raise exception 'GRANT.SIGNED_LOCKED 會員已經簽名，不能改回未選（要重簽請取消這筆重開）'; end if;
    end if;
    update ticket_grant_requests set sign_type = 'undecided', note = p_note, signed_snapshot = null where id = p_request;
  end if;
  return jsonb_build_object('ok', true);
end $f$;

-- 還原 fn_grant_checkout 為 20261128 原文（md5 da7f00ff8ffc46d1dfc3034517fb18cd）
do $ck$
declare v_def text; v_new text;
begin
  select pg_get_functiondef(oid) into v_def from pg_proc where oid = to_regprocedure('public.fn_grant_checkout(text,text,jsonb)');
  if (length(v_def) - length(replace(v_def, $o$    if coalesce(v_c.amount,0) <> v_paid then
      raise exception 'GRANT.CONTRACT_DRIFT 收款內容與已簽合約不同（合約 %、實際 %），請取消重開並重新簽署', coalesce(v_c.amount,0), v_paid;
    end if;
    if coalesce(v_c.sessions,0) <> v_total then   -- 20261202：金額相同但堂數不同也要擋
      raise exception 'GRANT.CONTRACT_DRIFT 收款內容與已簽合約不同（合約 % 堂、實際 % 堂），請取消重開並重新簽署', coalesce(v_c.sessions,0), v_total;
    end if;$o$, ''))) <> length($o$    if coalesce(v_c.amount,0) <> v_paid then
      raise exception 'GRANT.CONTRACT_DRIFT 收款內容與已簽合約不同（合約 %、實際 %），請取消重開並重新簽署', coalesce(v_c.amount,0), v_paid;
    end if;
    if coalesce(v_c.sessions,0) <> v_total then   -- 20261202：金額相同但堂數不同也要擋
      raise exception 'GRANT.CONTRACT_DRIFT 收款內容與已簽合約不同（合約 % 堂、實際 % 堂），請取消重開並重新簽署', coalesce(v_c.sessions,0), v_total;
    end if;$o$) then
    raise exception 'MIGRATION 中止：fn_grant_checkout 找不到唯一的取代位置（%）', 'reverse';
  end if;
  v_new := replace(v_def, $o$    if coalesce(v_c.amount,0) <> v_paid then
      raise exception 'GRANT.CONTRACT_DRIFT 收款內容與已簽合約不同（合約 %、實際 %），請取消重開並重新簽署', coalesce(v_c.amount,0), v_paid;
    end if;
    if coalesce(v_c.sessions,0) <> v_total then   -- 20261202：金額相同但堂數不同也要擋
      raise exception 'GRANT.CONTRACT_DRIFT 收款內容與已簽合約不同（合約 % 堂、實際 % 堂），請取消重開並重新簽署', coalesce(v_c.sessions,0), v_total;
    end if;$o$, $n$    if coalesce(v_c.amount,0) <> v_paid then
      raise exception 'GRANT.CONTRACT_DRIFT 收款內容與已簽合約不同（合約 %、實際 %），請取消重開並重新簽署', coalesce(v_c.amount,0), v_paid;
    end if;$n$);
  execute v_new;   -- create or replace：屬性、ACL 不變，只多（或少）這一個 if
  if md5((select prosrc from pg_proc where oid = to_regprocedure('public.fn_grant_checkout(text,text,jsonb)'))) <> 'da7f00ff8ffc46d1dfc3034517fb18cd' then
    raise exception 'MIGRATION 中止：取代後的 fn_grant_checkout 本體 md5 不符（整段回滾）';
  end if;
end $ck$;


do $post$ begin
  if md5((select prosrc from pg_proc where oid = to_regprocedure('public.fn_member_sign_contract(text,text)'))) <> '8d4b02dc2ad436ddc67bd092afe444be'
     or md5((select prosrc from pg_proc where oid = to_regprocedure('public.fn_grant_checkout(text,text,jsonb)'))) <> 'da7f00ff8ffc46d1dfc3034517fb18cd'
     or md5((select prosrc from pg_proc where oid = to_regprocedure('public.fn_grant_request_set_sign(text,text,text)'))) <> '0fa62e1730a2303ce21eb89fb2f2d490' then
    raise exception 'ROLLBACK 中止：還原後的函式本體與預期不符（整段回滾）';
  end if;
end $post$;
commit;
