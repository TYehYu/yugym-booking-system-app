-- 回復（保全式）：20261128_voucher_hold_checkout.sql
-- ⚠ 尚未在任何資料庫執行。
-- 保全式＝只拿掉「行為」（守門觸發器、恆等式觸發器、RPC、輔助函式），**不刪任何資料表、欄位與證據**：
--   保留 voucher_holds／grant_ops／grant_undos／grant_jobs／grant_invoice_inputs／grant_flow_state 與其資料，
--   保留 ticket_grant_requests.flow_ver／hold_state／signed_snapshot 欄位，
--   保留證據保護觸發器（grant_ops／grant_undos 不可改、預留不可刪、帶 gop: 的帳本不可改）及其函式，
--   所以回復之後，已發生的新結帳紀錄仍然無法被改寫或刪除。
-- 先決條件（本檔強制檢查，不合格整個中止、沒有任何變更）：
--   ① 模式必須是 legacy（請先用 fn_grant_flow_set('legacy') 切回；該函式會確認沒有有效預留與新流程待結帳單）
--   ② 沒有 active 預留
--   ③ 沒有 flow_ver=2 且 pending 的單
-- ⚠ 前端若已是新版（呼叫這些 RPC），回復資料庫前請先退回前端版本，否則新版結帳／取消會失敗（失敗時沒有任何資料變動）。
begin;
set local lock_timeout = '10s';

do $chk$
declare v_mode text; v_h integer; v_p integer;
begin
  select mode into v_mode from public.grant_flow_state where id = 1;
  select count(*) into v_h from public.voucher_holds where status = 'active';
  select count(*) into v_p from public.ticket_grant_requests where status = 'pending' and flow_ver = 2;
  if coalesce(v_mode,'legacy') <> 'legacy' then
    raise exception 'ROLLBACK 中止：目前模式為 %，請先 select fn_grant_flow_set(''legacy'')', v_mode; end if;
  if v_h > 0 or v_p > 0 then
    raise exception 'ROLLBACK 中止：仍有 % 筆有效預留、% 筆新流程待結帳單', v_h, v_p; end if;
end $chk$;

-- 守門與恆等式觸發器
drop trigger if exists trg_guard_requests on public.ticket_grant_requests;
drop trigger if exists trg_guard_tickets on public.member_tickets;
drop trigger if exists trg_guard_purchases_del on public.purchases;
drop trigger if exists trg_guard_contracts_del on public.contracts;
drop trigger if exists trg_vh_invariant_h on public.voucher_holds;
drop trigger if exists trg_vh_invariant_t on public.member_tickets;
drop trigger if exists trg_vh_no_change_held on public.member_tickets;

-- RPC 與輔助函式（精確簽章；不用 CASCADE）
drop function if exists public.fn_grant_request_put(text, jsonb, integer, text);
drop function if exists public.fn_grant_request_cancel(text, text, text);
-- 既有二參數取消入口：套用前存在 → 逐字還原原版並核對 md5；套用前不存在 → 移除包裝。再移除 core（內部函式）
do $rest$
declare v text;
begin
  select cancel2_orig_md5 into v from public.grant_flow_state where id = 1;
  if v is null then
    drop function if exists public.fn_grant_request_cancel(text, text);
  else
    execute $orig$CREATE OR REPLACE FUNCTION public.fn_grant_request_cancel(p_request_id text, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_cid  text;
  v_r    record;
  v_n    int;
  v_rows int;
  v_left int;
begin
  -- ⚠ 刻意沒有 exception 區塊：任何資料庫錯誤一律往外丟，整個請求中止、全部回滾，呼叫端收到的是真正的錯誤。
  --   （exception 區塊雖然也會回滾區塊內的寫入，但會把錯誤變成 ok:false 的「正常回傳」，容易被前端吞掉。）
  if not coalesce(is_staff_desk(), false) then
    return jsonb_build_object('ok', false, 'error_code', 'NOT_DESK');          -- 教練不能取消合約／申請（業務拒絕，不是資料庫錯誤）
  end if;
  select contract_id into v_cid from ticket_grant_requests where id = p_request_id;
  if not found then return jsonb_build_object('ok', false, 'error_code', 'NO_REQUEST'); end if;
  -- 鎖序：合約列 → 申請列（與直接 delete contracts 同序）
  if v_cid is not null then perform 1 from contracts where id = v_cid for update; end if;
  select * into v_r from ticket_grant_requests where id = p_request_id for update;
  if not found or v_r.contract_id is distinct from v_cid then
    raise exception 'CANCEL.REQUEST_CHANGED';                                  -- 兩次讀取之間被改過：中止，不猜
  end if;
  if v_r.status <> 'pending' then return jsonb_build_object('ok', false, 'error_code', 'NOT_PENDING'); end if;

  select count(*) into v_n from bookings
   where contract_id = v_r.contract_id and v_r.contract_id is not null
     and pending_contract is true and ticket_id is null and status::text <> 'cancelled'
     and member_id is not distinct from v_r.member_id;

  if exists (
    select 1
    from bookings
    where contract_id = v_r.contract_id
      and v_r.contract_id is not null
      and status::text <> 'cancelled'
      and not (
        pending_contract is true
        and ticket_id is null
      )
  ) then
    raise exception 'CANCEL.CONVERTED_BOOKINGS_EXIST';
  end if;

  update ticket_grant_requests
     set status = 'cancelled', cancel_reason = nullif(btrim(coalesce(p_reason, '')), ''),
         reviewed_by = current_employee_id(), reviewed_at = now()
   where id = p_request_id and status = 'pending';                                       -- 觸發連動取消卡位
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then raise exception 'CANCEL.REQUEST_NOT_UPDATED'; end if;

  -- 事後驗證：同合約不得還有「未取消的無票卡位」，否則整筆中止（例如有人用維運連線繞過守衛塞進來的）
  select count(*) into v_left from bookings
   where contract_id = v_r.contract_id and v_r.contract_id is not null
     and pending_contract is true and ticket_id is null and status::text <> 'cancelled';
  if v_left > 0 then raise exception 'CANCEL.HOLDS_REMAIN:%', v_left; end if;

  if v_r.contract_id is not null then
    delete from contracts where id = v_r.contract_id;
    get diagnostics v_rows = row_count;
    if v_rows <> 1 then raise exception 'CANCEL.CONTRACT_NOT_DELETED'; end if;
  end if;
  return jsonb_build_object('ok', true, 'cancelled_holds', v_n);
end
$function$$orig$;
    if md5(pg_get_functiondef(to_regprocedure('public.fn_grant_request_cancel(text,text)'))) <> v then
      raise exception 'ROLLBACK 中止：還原後的 fn_grant_request_cancel(text,text) 與套用前原版不符';
    end if;
  end if;
  drop function if exists public.fn_grant_request_cancel_core(text, text);
end $rest$;
drop function if exists public.fn_grant_request_set_sign(text, text, text);
drop function if exists public.fn_voucher_adjust(text, text, integer, text);
drop function if exists public.fn_voucher_available(text, text, text);
drop function if exists public.fn_grant_checkout(text, text, jsonb);
drop function if exists public.fn_grant_undo(text, text);
drop function if exists public.fn_grant_job_claim(text, text);
drop function if exists public.fn_grant_job_finish(text, text, text, text, boolean, jsonb);
drop function if exists public.fn_grant_job_resolve(text, text, text, text);
drop function if exists public.fn_grant_jobs_open();
drop function if exists public.fn_grant_orphan_contracts();
drop function if exists public.fn_grant_flow_set(text);
drop function if exists public.fn_grant_backfill_classify(text, text);
drop function if exists public.fn_grant_backfill_plan();
drop function if exists public.fn_grant_backfill_apply(text, jsonb);
drop function if exists public.fn_grant_conflict_resolve(text, text, text);
drop function if exists public.fn_ticket_swap(text, text, text, jsonb, text);
drop function if exists public.fn_ticket_issue_from_app(text, text, text, text);
drop function if exists public.fn_ticket_legacy_import(text, text, text, text, integer, integer, integer, numeric, text, jsonb, date, date, date, text);
drop function if exists public.fn_guard_requests();
drop function if exists public.fn_guard_tickets();
drop function if exists public.fn_guard_deletes();
drop function if exists public.fn_voucher_invariant();
drop function if exists public.fn_voucher_no_change_held();
drop function if exists public.fn_grant_insert_row(text, jsonb, text);
drop function if exists public.fn_grant_lookup(text, text, text);
drop function if exists public.fn_grant_op_input(text);
drop function if exists public.fn_grant_op_status(text);
drop function if exists public.fn_grant_check_payload(jsonb);
drop function if exists public.fn_voucher_type_of(text);
drop function if exists public.fn_grant_signed_fields(jsonb);
drop function if exists public.fn_grant_gate(boolean);
drop function if exists public.fn_grant_actor(boolean);
drop function if exists public.fn_voucher_free(text, text, text);
drop function if exists public.fn_grant_mode();
drop function if exists public.fn_is_rpc_context();
drop function if exists public.fn_grant_guard_msg(text);

-- 保留：資料表、欄位、證據保護觸發器與其函式（fn_grant_evidence_guard、fn_voucher_holds_guard、fn_grant_log_guard）；
--   service_role 仍可直接 INSERT 證據表（伺服端金鑰，信任邊界見 README §信任邊界）；UPDATE／DELETE／TRUNCATE 任何角色都被觸發器擋下。
commit;
