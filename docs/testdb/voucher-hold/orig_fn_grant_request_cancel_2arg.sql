-- 測試庫 kucvxpjatptfckhlxptj 上「原有」的 public.fn_grant_request_cancel(text,text) 完整定義（逐字，來源：Codex 唯讀前置診斷 PREFLIGHT.json，2026-11-29）。
-- md5(pg_get_functiondef)=3e543e2e28154f31e97822619cd4099d；owner=postgres；ACL={postgres=X/postgres,authenticated=X/postgres}；config=search_path=public, pg_temp。
-- 用途：① migration 預檢以此 md5 釘住「只接受已知原版」② 回復檔逐字還原 ③ 本機測試以此為舊入口。
CREATE OR REPLACE FUNCTION public.fn_grant_request_cancel(p_request_id text, p_reason text DEFAULT NULL::text)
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
$function$
;
