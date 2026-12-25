# 教練本人課程請假：後端角色限制（業務規格＋待驗清單）

**只是規格與待驗清單，沒有執行。**（12/26 依 Dot 00:48、業主 00:51 裁定更新：R4 改限主管以上、提示字、待驗 T8；此後不再查正式庫。） 沒有寫入正式庫或測試庫，沒有改權限。下面的 SQL 是草稿，要業主本人同意、Dot 核過，才由有權限的人在測試環境先跑。

依據：使用者 12/22 13:31 確認「教練自己的課程請假要主管以上審核；桌機和主管手機同樣入口／提示／結果，兩邊驗收才一起上線；一般教練只看到『請洽主管』；團課學生 24 小時規則不變」；12/25 21:24 選「兩件都照建議」第 1 項：後端也擋，方案先給 Dot，寫庫要業主本人同意。

## 1. 現況（2026-12-26 01:xx 在正式庫唯讀查）

| 項目 | 現況 |
|---|---|
| `bookings` 的更新權限（RLS `bookings_update`） | `is_staff_desk()`（管理員、櫃檯、在職的主管教練）可改**全部**預約；一般教練可改**自己當主責**的預約 |
| `fn_coach_leave_comp`（請假展延 7 天，SECURITY DEFINER） | 允許 `is_staff_desk()`，**也允許一般教練對自己主責或代課的那堂**呼叫 |
| 登記請假的寫法 | 前端 `_bkCoachLeaveGo` 直接 `dbPut('bookings')` 把 `status` 改成 `coach_leave`，再呼叫 `fn_coach_leave_comp`，再補排班 |
| 復原的寫法 | 前端 `_bkCoachLeaveUndo` 直接改 `member_tickets`（扣回堂數、收回展延）、寫 `ticket_logs`、把 `bookings.status` 改回 `booked` |
| 其他離開 `coach_leave` 的路 | 「未到場結課」`coach_leave → completed`；未到課撤回時可能回到 `coach_leave` |
| 目前資料 | `status='coach_leave'` 的預約 **0 筆**；在職員工：管理員 2、主管教練 2、一般教練 9、櫃檯 1 |

結論：手機上「請找主管」只是畫面；櫃檯或一般教練用桌機、舊版畫面或直接呼叫 API 都寫得進去。

## 2. 要擋的業務規則（請 Dot 與業主確認每一條）

| # | 規則 | 誰可以 | 擋法 |
|---|---|---|---|
| R1 | 把預約**改成**教練請假（`status` 從非 `coach_leave` → `coach_leave`，含新增時就是 `coach_leave`） | 管理員、在職主管教練 | `bookings` 觸發器 |
| R2 | **復原**教練請假（`coach_leave` → `booked`） | 同上 | 同一個觸發器 |
| R3 | 請假展延 7 天（`fn_coach_leave_comp`） | 同上（拿掉一般教練與櫃檯） | 函式開頭的角色判斷 |
| R4 | 已登記教練請假的課**變更結課結果**（`coach_leave` → `completed` 等任何離開 `coach_leave` 的改動） | 管理員、在職主管教練（**業主 12/26 00:51 裁定**，經 Dot 轉述：「已登記教練請假的課，復原及變更結課結果均由主管以上處理」；不另開櫃檯例外） | 同一個觸發器 |
| R5 | 團課請假（整堂取消） | 不變，照現行與 24 小時規則 | 不動 |
| R6 | 系統與後台（`service_role`、`postgres`、排程） | 一律放行 | 觸發器開頭判斷 |

「主管以上」的判斷建議沿用既有輔助函式的寫法：`is_admin()`，或 `employees` 本人 `role='coach' and is_manager and status<>'inactive'`（與 `is_staff_desk()` 內部相同條件，但**不含櫃檯**）。建議新增一支 `is_manager_or_admin()`，不要改 `is_staff_desk()`（它被很多 policy 用，改了會影響櫃檯其他功能）。

## 3. SQL 草稿（未執行）

```sql
-- 1) 判斷函式（新）
create or replace function public.is_manager_or_admin() returns boolean
language sql stable security definer set search_path to 'public','pg_temp' as $$
  select case when hr08.caller_blocked() then false
         else (current_staff_role() = 'admin'
           or exists(select 1 from employees e where e.auth_id = auth.uid()
                     and e.role = 'coach' and coalesce(e.is_manager,false)
                     and e.status is distinct from 'inactive')) end;
$$;
revoke all on function public.is_manager_or_admin() from public, anon;
grant execute on function public.is_manager_or_admin() to authenticated, service_role;

-- 2) bookings 觸發器：改成 coach_leave（R1）、以及任何離開 coach_leave 的改動（R2 復原、R4 變更結課結果）都要主管以上
-- ⚠ 這支刻意「不」用 security definer：definer 函式裡 current_user 會變成函式擁有者（postgres），
--    下一行的放行判斷就會對所有人成立、等於沒擋。角色判斷交給本身是 definer 的 is_manager_or_admin()。
create or replace function public.fn_coach_leave_role_guard() returns trigger
language plpgsql set search_path to 'public','pg_temp' as $$
begin
  if current_user in ('postgres','supabase_admin','service_role') then return new; end if;
  if tg_op = 'INSERT' then
    if new.status = 'coach_leave' and not is_manager_or_admin() then
      raise exception 'COACH_LEAVE.MANAGER_ONLY' using errcode = '42501'; end if;
    return new;
  end if;
  if (old.status is distinct from 'coach_leave') and new.status = 'coach_leave'
     and not is_manager_or_admin() then
    raise exception 'COACH_LEAVE.MANAGER_ONLY' using errcode = '42501'; end if;
  if old.status = 'coach_leave' and new.status is distinct from 'coach_leave' and not is_manager_or_admin() then
    raise exception 'COACH_LEAVE.MANAGER_ONLY' using errcode = '42501'; end if;
  return new;
end $$;
create trigger trg_coach_leave_role_guard
  before insert or update of status on public.bookings
  for each row execute function public.fn_coach_leave_role_guard();

-- 3) fn_coach_leave_comp（R3）：hr08_priv 版本把
--      v_desk := coalesce(is_staff_desk(), false); 以及「一般教練本人」那段
--    改成：if not coalesce(is_manager_or_admin(), false) then
--            return jsonb_build_object('ok', false, 'error_code', 'COMP.FORBIDDEN'); end if;
--    （其餘不動；完整新版函式要照正式版全文改，交件時附逐行 diff）
```

## 4. 影響

- **前端**：手機主管端（`claude/mobile-leave-approval-1400`）已經只給主管以上按；桌機要同批對齊（Work 的 R1）。被擋時前端會收到 `42501` 與 `COACH_LEAVE.MANAGER_ONLY`，`dbPut` 的錯誤 toast 要顯示「請找主管登記」，**這段前端要一起改**，否則使用者只看到一般錯誤。
- **櫃檯**：不能再登記、復原教練請假，也不能變更已請假課的結課結果（業主 12/26 00:51 裁定）；一般未請假課程的結課與其他改預約功能不受影響（觸發器只看 `status` 進出 `coach_leave`）。
- **一般教練**：不能替自己的課登記請假（符合規則「請洽主管」）。
- **既有資料**：`coach_leave` 目前 0 筆，沒有要回補的資料。
- **快取**：觸發器擋下時沒有寫入，不需要 `dbCacheClear`；成功路徑與現在相同。
- **費用**：0 元，不需升級。

## 5. 回退

```sql
drop trigger if exists trg_coach_leave_role_guard on public.bookings;
drop function if exists public.fn_coach_leave_role_guard();
-- fn_coach_leave_comp：用改之前存下的正式版全文 create or replace 回去
drop function if exists public.is_manager_or_admin();
```

## 6. 待驗清單（在測試環境、合成資料，四種身分各登入一次）

| # | 身分 | 動作 | 預期 |
|---|---|---|---|
| T1 | 管理員 | 登記一堂教練課請假 | 成功；`status=coach_leave`、展延 7 天、排班補登 |
| T2 | 主管教練 | 同 T1 | 成功 |
| T3 | 櫃檯 | 同 T1（桌機、直接呼叫 API 都試） | 失敗 `COACH_LEAVE.MANAGER_ONLY`，資料不變 |
| T4 | 一般教練 | 替自己主責的課登記 | 失敗，資料不變；畫面寫「請找主管登記」 |
| T5 | 一般教練 | 直接呼叫 `fn_coach_leave_comp` | `COMP.FORBIDDEN`，帳本不變 |
| T6 | 管理員、主管 | 復原 | 成功；堂數、效期、帳本照現行 |
| T7 | 櫃檯、一般教練 | 復原 | 失敗，資料不變 |
| T8 | 櫃檯、一般教練 | 對 `coach_leave` 的課做「未到場結課」或其他結課變更 | 失敗 `COACH_LEAVE.MANAGER_ONLY`，資料不變；畫面寫「請找主管處理」 |
| T8b | 管理員、主管 | 同 T8 | 成功，結果照現行 |
| T9 | 櫃檯 | 改一般預約（改時間、取消、簽到） | 照舊成功（不受影響） |
| T10 | 團課 | 教練請假走整堂取消 | 照舊，學員 24 小時規則不變 |
| T11 | `service_role`（Edge Function） | 任一進出 `coach_leave` | 放行 |
| T11b | 一般教練、櫃檯 | 經由 SECURITY DEFINER 函式間接改 `status`（這些函式以 postgres 身分執行，觸發器會放行） | 正式庫唯讀查到程式碼裡提到 `coach_leave` 的有 4 支：`hr08_priv.fn_checkin_booking`、`hr08_priv.fn_move_booking_ticket`、`public.fn_coach_leave_comp_week`、`public.handle_checkin_reward`。**還沒逐支讀**，施工前要確認它們不會把預約改進或改出 `coach_leave`；若會，就在那支函式內加同樣的 `is_manager_or_admin()` 判斷 |
| T12 | 桌機＋手機 | 同一堂兩邊看到的入口、提示、結果 | 一致 |

## 7. 要業主與 Dot 決定的

1. ~~R4「未到場結課」要不要也限主管以上~~ → 業主 12/26 00:51 已裁定：限主管以上，不另開櫃檯例外。
2. 被擋時的提示字：照 Dot 12/26 00:48，沿用「請找主管登記／復原／處理」（登記、復原、變更結課結果三種情境各用一個），桌機手機一致。
3. 上線順序：桌機 R1 ＋ 手機主管端 ＋ 這支 SQL 同一天；SQL 建議在打烊後（21:00 後）跑。
