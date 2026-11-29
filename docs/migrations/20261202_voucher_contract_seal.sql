-- 折抵券：簽署與合約內容封存（P1-01A／B、P1-06／07 的最終增量 migration；直接接在 20261128 之後，**取代**開發過程中的 20261201 中間版本，正式發布路徑只有這一份）
-- 執行狀態（2026-11-29）：測試庫 kucvxpjatptfckhlxptj 已套用→驗證→回復→清理（目前不在測試庫）；正式庫 rlpiomzplckzqnqrvrwc **未套用**（須使用者明確授權；僅做過唯讀前置檢查）。前置：20261128 已套用（20261201 不需要、也不應套用）。
-- 問題（GPT 第二輪複審）：
--  A. 20261128 的 set_sign 只改單據（合約狀態與內容由前端第二次寫入）；開發過程中的 20261201 只把「簽署狀態」做成原子，已被本檔取代；合約本文／金額／填寫快照仍是前端第二次寫入。金額相同但堂數或其他條件不同、第二次寫入失敗、
--     使用者忽略提示或重新載入後直接結帳，資料庫都無法判斷合約內容是否就是送簽的那一份（CONTRACT_DRIFT 只比金額）。
--  B. 前端以整列 dbPut('contracts') 回寫：會員在櫃台讀取合約之後、回寫之前完成電子簽名，簽名與 signed_at 會被舊資料蓋成空值（lost-update）；
--     而 fn_member_sign_contract 不檢查 sign_type，會員在任何尚未簽回的合約上都能簽（含「還沒選簽署方式」），也不檢查簽的是不是畫面上那一版。
-- 修正（全在資料庫端，不靠前端提示）：
--  1. contracts 新增 content_rev（內容版本，預設 0；觸發器在 body_snapshot／fill_snapshot／amount／sessions 變動時 +1，不接受 client 傳值）。
--  2. 守衛觸發器 trg_contract_seal（BEFORE UPDATE，只管 authenticated／anon 的直接寫入；RPC／擁有者／service_role 放行）：
--     · 已有簽名（signature）：簽名、signed_at、sign_type、本文、填寫快照、金額、堂數、方案名、會員一律不可改（CONTRACT.SIGNED_IMMUTABLE）；
--     · 任何狀態下 authenticated 都不得直接改 signature／signed_at／sign_type（CONTRACT.SIGNATURE_VIA_RPC／CONTRACT.SIGN_STATE_VIA_RPC）：只有送簽、取消簽署、會員電子簽三條 RPC（SECURITY DEFINER）能改；
--     · 已簽回（紙本）或已送簽（remote／paper，未簽）：本文、填寫快照、金額、堂數、方案名、會員不可改。
--     內容只有在「還沒選簽署方式（undecided）且沒簽名」時能直接改；要改已送簽的內容，必須先走 RPC 取消簽署。
--     另有 INSERT 守衛 trg_contract_seal_ins：櫃台只能建「未選簽署方式、無簽名」的新合約（現場平板電子簽已廢除，沒有建立時就簽署的合法路徑）。
--  3. 新 RPC fn_grant_request_sign_set（8 參數）：單據簽署狀態＋簽署快照＋合約內容（本文、填寫快照、金額、堂數）＋合約簽署狀態＋備註，同一交易；
--     金額須等於單據 payload.paidAmount、堂數須等於 payload.total（GRANT.CONTRACT_MISMATCH）；已送簽（電子未簽回／紙本／已簽名）的合約：相同內容重送＝冪等（不寫任何東西）、不同內容＝GRANT.UNSIGN_FIRST（必須先取消簽署）。
--  4. fn_member_sign_contract：改為三參數主體（多 p_rev＝會員畫面上讀到的 content_rev）；二參數保留為相容包裝，但一律傳 null 而 p_rev 必填，所以二參數（舊 PWA）簽名一律被拒（CONTRACT.REV_REQUIRED）。
--     新增檢查：sign_type 必須是 remote（CONTRACT.NOT_REMOTE）；**p_rev 必填**（空＝舊頁面，CONTRACT.REV_REQUIRED）；p_rev 與目前 content_rev 不同＝畫面已過期（CONTRACT.STALE，沒有任何寫入）。
--  5. fn_grant_request_set_sign（三參數，舊前端用）：任何非取消簽署的 p_kind（remote／paper／electronic）一律拒絕（GRANT.UPGRADE_FRONTEND，沒有任何變更）；取消簽署（undecided）維持原行為。
--  6. fn_grant_checkout：合約簽回後的核對由「只比金額」改為「金額＋堂數」（只增加一個 if；其餘逐字不變）。
-- 回復：content_rev 欄位與其餘物件全部由回復檔移除／還原（20261202_voucher_contract_seal_rollback.sql）。
begin;
set local lock_timeout = '10s';
do $chk$ begin
  if to_regprocedure('public.fn_grant_request_set_sign(text,text,text)') is null
     or md5((select prosrc from pg_proc where oid = to_regprocedure('public.fn_grant_request_set_sign(text,text,text)'))) <> '0fa62e1730a2303ce21eb89fb2f2d490' then
    raise exception 'MIGRATION 中止：fn_grant_request_set_sign 不是 20261128 原版（md5 不符；若已套用過 20261201 請先用其回復檔還原）；不覆蓋';
  end if;
  if to_regprocedure('public.fn_grant_checkout(text,text,jsonb)') is null
     or md5((select prosrc from pg_proc where oid = to_regprocedure('public.fn_grant_checkout(text,text,jsonb)'))) <> 'da7f00ff8ffc46d1dfc3034517fb18cd' then
    raise exception 'MIGRATION 中止：fn_grant_checkout 的本體不是預期的版本（md5 不符）；不覆蓋';
  end if;
  if to_regprocedure('public.fn_member_sign_contract(text,text)') is null
     or md5((select prosrc from pg_proc where oid = to_regprocedure('public.fn_member_sign_contract(text,text)'))) <> '8d4b02dc2ad436ddc67bd092afe444be' then
    raise exception 'MIGRATION 中止：fn_member_sign_contract 的本體不是預期的版本（md5 不符）；不覆蓋';
  end if;
  if to_regprocedure('public.fn_member_sign_contract(text,text,integer)') is not null
     or to_regprocedure('public.fn_grant_request_sign_set(text,text,text,text,text,text,numeric,integer)') is not null
     or exists (select 1 from pg_trigger where tgname in ('trg_contract_seal','trg_contract_seal_ins') and tgrelid = 'public.contracts'::regclass) then
    raise exception 'MIGRATION 中止：已存在本 migration 的物件（可能已套用過）；沒有任何變更';
  end if;
  if (select count(*) from information_schema.columns where table_schema='public' and table_name='contracts'
       and column_name in ('id','member_id','plan_name','sessions','amount','sign_type','signed_at','signature','body_snapshot','fill_snapshot')) <> 10 then
    raise exception 'MIGRATION 中止：contracts 缺少必要欄位（需要 id,member_id,plan_name,sessions,amount,sign_type,signed_at,signature,body_snapshot,fill_snapshot）';
  end if;
end $chk$;

-- 1 內容版本 -----------------------------------------------------------------------------------
alter table public.contracts add column if not exists content_rev integer not null default 0;

-- 2 守衛觸發器 ---------------------------------------------------------------------------------
create or replace function public.fn_contract_seal_guard() returns trigger
language plpgsql security invoker set search_path to 'public','pg_temp' as $f$
declare v_content_changed boolean;
begin
  v_content_changed := (new.body_snapshot, new.fill_snapshot, new.amount, new.sessions)
                       is distinct from (old.body_snapshot, old.fill_snapshot, old.amount, old.sessions);
  new.content_rev := coalesce(old.content_rev, 0) + case when v_content_changed then 1 else 0 end;   -- client 傳什麼都不算
  if current_user not in ('authenticated','anon') then return new; end if;    -- RPC（SECURITY DEFINER，擁有者）、service_role、維護：放行
  if old.signature is not null then
    if new.signature is distinct from old.signature or new.signed_at is distinct from old.signed_at
       or new.sign_type is distinct from old.sign_type or v_content_changed
       or new.plan_name is distinct from old.plan_name or new.member_id is distinct from old.member_id then
      raise exception 'CONTRACT.SIGNED_IMMUTABLE 會員已經簽名，合約的簽名與簽署內容不可修改（要重簽請取消這筆發放、重開一份）';
    end if;
    return new;
  end if;
  if new.signature is not null then
    raise exception 'CONTRACT.SIGNATURE_VIA_RPC 簽名只能由會員透過簽署流程寫入';
  end if;
  if new.sign_type is distinct from old.sign_type or new.signed_at is distinct from old.signed_at then
    raise exception 'CONTRACT.SIGN_STATE_VIA_RPC 簽署方式與簽回時間只能經由簽署流程（送簽／取消簽署／會員電子簽）改變，不可直接寫入';
  end if;
  if old.signed_at is not null or old.sign_type in ('remote','paper') then
    if v_content_changed or new.plan_name is distinct from old.plan_name or new.member_id is distinct from old.member_id then
      raise exception 'CONTRACT.SEALED 合約已送簽或已簽回，內容不可直接修改（請先「取消簽署」，由系統同步改回未選）';
    end if;
  end if;
  return new;
end $f$;
create trigger trg_contract_seal before update on public.contracts for each row execute function public.fn_contract_seal_guard();
revoke all on function public.fn_contract_seal_guard() from public, anon, authenticated;
-- 2b 建立合約的守衛（INSERT）：櫃台只能建「未選簽署方式、無簽名」的新合約；簽署狀態一律走簽署 RPC。
--    （現場平板電子簽已廢除，建立合約不再有「建立時就帶簽名／簽回」的合法路徑；SECURITY DEFINER 函式與 service_role 不受限）
create or replace function public.fn_contract_insert_guard() returns trigger
language plpgsql security invoker set search_path to 'public','pg_temp' as $f$
begin
  new.content_rev := 0;
  if current_user not in ('authenticated','anon') then return new; end if;
  if new.signature is not null then
    raise exception 'CONTRACT.SIGNATURE_VIA_RPC 簽名只能由會員透過簽署流程寫入';
  end if;
  if new.signed_at is not null or coalesce(new.sign_type,'undecided') <> 'undecided' then
    raise exception 'CONTRACT.SIGN_STATE_VIA_RPC 新合約只能以「未選簽署方式」建立；送簽、紙本簽回、電子簽都必須經由簽署流程';
  end if;
  return new;
end $f$;
create trigger trg_contract_seal_ins before insert on public.contracts for each row execute function public.fn_contract_insert_guard();
revoke all on function public.fn_contract_insert_guard() from public, anon, authenticated;

-- 3 單據＋合約內容＋簽署狀態 同一交易 ---------------------------------------------------------
create or replace function public.fn_grant_request_sign_set(p_request text, p_kind text, p_note text, p_contract_note text,
                                                           p_body text, p_fill text, p_amount numeric, p_sessions integer)
returns jsonb
language plpgsql security definer set search_path to 'public','pg_temp' as $f$
declare r public.ticket_grant_requests%rowtype; c public.contracts%rowtype; v_has boolean := false; v_sealed boolean := false; v_sent boolean := false; v_same boolean := false;
        v_paid numeric; v_total integer; v_rev integer;
begin
  perform public.fn_grant_actor(false);
  perform public.fn_grant_gate(false);
  if p_kind not in ('undecided','remote','paper') then raise exception 'GRANT.BAD_ARGS 簽署方式不正確'; end if;
  select * into r from ticket_grant_requests where id = p_request;
  if not found then raise exception 'GRANT.NO_REQUEST 找不到這筆待結帳單'; end if;
  if r.contract_id is not null then select * into c from contracts where id = r.contract_id for update; v_has := found; end if;   -- 先鎖合約、再鎖單據（與結帳、會員簽名相同順序）
  select * into r from ticket_grant_requests where id = p_request for update;
  if r.status <> 'pending' then raise exception 'GRANT.NOT_PENDING 這筆已處理過（狀態：%）', r.status; end if;
  if p_kind <> 'undecided' then
    if r.payload is null then raise exception 'GRANT.BAD_ARGS 這筆沒有結帳內容，不能送簽'; end if;
    perform public.fn_grant_check_payload(r.payload);
    v_sealed := v_has and (c.signature is not null or c.signed_at is not null);
    if v_has and c.signature is not null and c.sign_type is distinct from p_kind then
      raise exception 'GRANT.ALREADY_SIGNED 會員已經簽名，不能改成另一種簽署方式（要重簽請取消這筆發放、重開一份）';
    end if;
    v_sent := v_has and (v_sealed or c.sign_type in ('remote','paper'));
    if v_sent then
      -- 已選定簽署方式（電子未簽回／紙本／已有簽名）：只有「相同內容＋相同方式」的重送算網路重試（冪等，不寫任何東西）；
      -- 要變更簽署方式或修改內容，一律必須先取消簽署（會員已簽名者連取消都不行，提示不同）。
      v_same := p_body is not distinct from c.body_snapshot and p_fill is not distinct from c.fill_snapshot
            and p_amount is not distinct from c.amount and p_sessions is not distinct from c.sessions;
      if c.signature is not null and not v_same then
        raise exception 'GRANT.ALREADY_SIGNED 會員已經簽名，合約內容不能再改（要重簽請取消這筆發放、重開一份）';
      end if;
      if not v_same or c.sign_type is distinct from p_kind then
        raise exception 'GRANT.UNSIGN_FIRST 此合約已選定簽署方式，若要變更簽署方式或修改合約內容，請先取消簽署後再重新操作（沒有任何變更）';
      end if;
      return jsonb_build_object('ok', true, 'content_rev', c.content_rev, 'idempotent', true);   -- 相同內容、相同方式重送：不寫任何東西
    elsif v_has then
      v_paid  := coalesce(nullif(r.payload->>'paidAmount','')::numeric, 0);
      v_total := coalesce(nullif(r.payload->>'total','')::int, 0);
      if p_body is null or btrim(p_body) = '' then
        raise exception 'GRANT.CONTRACT_CONTENT_REQUIRED 缺少合約本文，不能送簽（沒有任何變更）';
      end if;
      if p_amount is distinct from v_paid or p_sessions is distinct from v_total then
        raise exception 'GRANT.CONTRACT_MISMATCH 合約金額／堂數（% 元、% 堂）與單據（% 元、% 堂）不一致，不能送簽（沒有任何變更）',
          p_amount, p_sessions, v_paid, v_total;
      end if;
    end if;
    update ticket_grant_requests set sign_type = p_kind, note = p_note,
           signed_snapshot = public.fn_grant_signed_fields(r.payload) where id = p_request;
    if v_has then   -- 走到這裡一定是尚未選定簽署方式的合約（已選定者上面已冪等返回或拒絕）
      update contracts set body_snapshot = p_body, fill_snapshot = p_fill, amount = p_amount, sessions = p_sessions,
             sign_type = p_kind,
             signed_at = case when p_kind = 'paper' then coalesce(signed_at, now()) else signed_at end,
             note = case when nullif(btrim(p_contract_note),'') is null then note
                         else coalesce(nullif(note,'')||'｜','')||p_contract_note end
       where id = c.id;
    end if;
  else
    if v_has and c.signature is not null then
      raise exception 'GRANT.SIGNED_LOCKED 會員已經簽名，不能改回未選（要重簽請取消這筆重開）';
    end if;
    update ticket_grant_requests set sign_type = 'undecided', note = p_note, signed_snapshot = null where id = p_request;
    if v_has then
      update contracts set sign_type = 'undecided', signed_at = null,
             note = case when nullif(btrim(p_contract_note),'') is null then note
                         else coalesce(nullif(note,'')||'｜','')||p_contract_note end
       where id = c.id;
    end if;
  end if;
  if v_has then select content_rev into v_rev from contracts where id = c.id; end if;
  return jsonb_build_object('ok', true, 'content_rev', v_rev);
end $f$;
revoke all on function public.fn_grant_request_sign_set(text,text,text,text,text,text,numeric,integer) from public, anon;
grant execute on function public.fn_grant_request_sign_set(text,text,text,text,text,text,numeric,integer) to authenticated;

-- 4 會員電子簽：三參數主體（版本＋遠端簽署檢查）；二參數為相容包裝 ---------------------------
create or replace function public.fn_member_sign_contract(p_contract_id text, p_signature text, p_rev integer)
returns jsonb
language plpgsql security definer set search_path to 'public','pg_temp' as $f$
declare c contracts%rowtype;
begin
  select * into c from contracts where id = p_contract_id for update;     -- 與櫃台取消簽署／改內容同一把列鎖：先到先做
  if not found then return jsonb_build_object('ok',false,'error_code','CONTRACT.NOT_FOUND'); end if;
  if current_member_id() is null or c.member_id <> current_member_id() then
    return jsonb_build_object('ok',false,'error_code','AUTH.FORBIDDEN');
  end if;
  if c.signed_at is not null then return jsonb_build_object('ok',true,'already',true); end if;
  if c.sign_type is distinct from 'remote' then
    return jsonb_build_object('ok',false,'error_code','CONTRACT.NOT_REMOTE');           -- 櫃台還沒送電子簽（或已改回未選／紙本）
  end if;
  if p_rev is null then
    return jsonb_build_object('ok',false,'error_code','CONTRACT.REV_REQUIRED');         -- 沒帶版本（舊頁面／舊 PWA）：安全拒絕，不能簽沒讀過的版本
  end if;
  if p_rev is distinct from coalesce(c.content_rev,0) then
    return jsonb_build_object('ok',false,'error_code','CONTRACT.STALE');                -- 畫面上的不是目前這一版：請重新開啟
  end if;
  if p_signature is null or length(p_signature) < 200 then
    return jsonb_build_object('ok',false,'error_code','SIGNATURE.INVALID');
  end if;
  update contracts set signature = p_signature, signed_at = now() where id = c.id;
  return jsonb_build_object('ok',true,'contract_id',c.id);
exception when others then return jsonb_build_object('ok',false,'error_code',sqlerrm);
end $f$;
revoke all on function public.fn_member_sign_contract(text,text,integer) from public, anon;
grant execute on function public.fn_member_sign_contract(text,text,integer) to authenticated;

create or replace function public.fn_member_sign_contract(p_contract_id text, p_signature text)
returns jsonb
language sql security definer set search_path to 'public','pg_temp' as $f$
  select public.fn_member_sign_contract(p_contract_id, p_signature, null::integer)
$f$;

-- 5 舊前端用的三參數：薄轉接（取消簽署→sign_set；其他 p_kind 一律 GRANT.UPGRADE_FRONTEND） ---------------------------------
create or replace function public.fn_grant_request_set_sign(p_request text, p_kind text, p_note text)
returns jsonb
language plpgsql security definer set search_path to 'public','pg_temp' as $f$
begin
  -- 薄轉接：沒有自己的簽署規則。只有取消簽署（undecided）轉給唯一核心 fn_grant_request_sign_set；
  -- remote／paper 需要一併送出合約內容、electronic 沒有合法呼叫者（只會鎖單據快照、不同步合約）→ 一律安全拒絕，不靠使用者自己更新頁面。
  if p_kind is distinct from 'undecided' then
    raise exception 'GRANT.UPGRADE_FRONTEND 此頁面版本過舊，無法送出簽署方式（新版會一併送出合約內容）；請重新整理頁面更新到新版後再操作，沒有任何變更';
  end if;
  return public.fn_grant_request_sign_set(p_request, 'undecided', p_note, null, null, null, null, null);
end $f$;

-- 6 結帳：合約核對 金額＋堂數（以 md5 前後置檢查＋唯一位置取代，與 20261128 的本體只差這一個 if；取代後本體 md5 ded92ef9…）--------------------------------
do $ck$
declare v_def text; v_new text;
begin
  select pg_get_functiondef(oid) into v_def from pg_proc where oid = to_regprocedure('public.fn_grant_checkout(text,text,jsonb)');
  if (length(v_def) - length(replace(v_def, $o$    if coalesce(v_c.amount,0) <> v_paid then
      raise exception 'GRANT.CONTRACT_DRIFT 收款內容與已簽合約不同（合約 %、實際 %），請取消重開並重新簽署', coalesce(v_c.amount,0), v_paid;
    end if;$o$, ''))) <> length($o$    if coalesce(v_c.amount,0) <> v_paid then
      raise exception 'GRANT.CONTRACT_DRIFT 收款內容與已簽合約不同（合約 %、實際 %），請取消重開並重新簽署', coalesce(v_c.amount,0), v_paid;
    end if;$o$) then
    raise exception 'MIGRATION 中止：fn_grant_checkout 找不到唯一的取代位置（%）', 'forward';
  end if;
  v_new := replace(v_def, $o$    if coalesce(v_c.amount,0) <> v_paid then
      raise exception 'GRANT.CONTRACT_DRIFT 收款內容與已簽合約不同（合約 %、實際 %），請取消重開並重新簽署', coalesce(v_c.amount,0), v_paid;
    end if;$o$, $n$    if coalesce(v_c.amount,0) <> v_paid then
      raise exception 'GRANT.CONTRACT_DRIFT 收款內容與已簽合約不同（合約 %、實際 %），請取消重開並重新簽署', coalesce(v_c.amount,0), v_paid;
    end if;
    if coalesce(v_c.sessions,0) <> v_total then   -- 20261202：金額相同但堂數不同也要擋
      raise exception 'GRANT.CONTRACT_DRIFT 收款內容與已簽合約不同（合約 % 堂、實際 % 堂），請取消重開並重新簽署', coalesce(v_c.sessions,0), v_total;
    end if;$n$);
  execute v_new;   -- create or replace：屬性、ACL 不變，只多（或少）這一個 if
  if md5((select prosrc from pg_proc where oid = to_regprocedure('public.fn_grant_checkout(text,text,jsonb)'))) <> 'ded92ef999a8a6246311275e18d88885' then
    raise exception 'MIGRATION 中止：取代後的 fn_grant_checkout 本體 md5 不符（整段回滾）';
  end if;
end $ck$;


commit;
