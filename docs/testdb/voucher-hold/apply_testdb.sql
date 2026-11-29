-- 套用（測試庫專用；尚未執行）。專案：kucvxpjatptfckhlxptj。正式庫 rlpiomzplckzqnqrvrwc 不得使用本檔。
-- 步驟（每一步都要你另行授權）：
--   0. 唯讀：執行 verify_readonly.sql 的「前置核對」段，確認沒有折抵券被預約引用、必要欄位齊全，並存下結果。
--   1. 保全快照：下面的 zz_vh_pre（建立後不會被 migration 觸碰；回復後用 verify_readonly.sql 比對）。
--   2. 套用：**不要直接貼 migration**。先唯讀執行 snapshot_readonly.sql 取得環境快照（存成 JSON），用
--        node docs/testdb/voucher-hold/gen_guarded.js --env TESTDB --pre pre.json 產生 apply_TESTDB.sql（內含環境守門：員工名單指紋、欄位／觸發器指紋、既有函式逐項比對），
--        再套用該檔。正式庫另用 --env PROD 與正式庫自己的快照產生 apply_PROD.sql，且須你另行授權。沒有快照時守門檔會失敗即關閉。
--   3. 預設模式為 legacy（新舊行為與現在完全相同）。上線切換順序見 README：
--        select fn_grant_flow_set('paused');  → 部署新前端 → select fn_grant_backfill_plan(); → 人工核對 →
--        select fn_grant_backfill_apply('<op>','<plan_hash>');  → select fn_grant_flow_set('enforce');
--   4. 執行 tests.sql（假資料、結束清除）。
begin;
create table if not exists public.zz_vh_pre as
select 'member_tickets' as t, count(*) as n, md5(coalesce(string_agg(md5(x::text), '' order by x.id),'')) as h from public.member_tickets x
union all select 'ticket_logs', count(*), md5(coalesce(string_agg(md5(x::text), '' order by x.id),'')) from public.ticket_logs x
union all select 'purchases', count(*), md5(coalesce(string_agg(md5(x::text), '' order by x.id),'')) from public.purchases x
union all select 'contracts', count(*), md5(coalesce(string_agg(md5(x::text), '' order by x.id),'')) from public.contracts x
union all select 'ticket_grant_requests', count(*), md5(coalesce(string_agg(md5((to_jsonb(x) - 'flow_ver' - 'hold_state' - 'signed_amount')::text), '' order by x.id),'')) from public.ticket_grant_requests x
union all select 'members', count(*), md5(coalesce(string_agg(md5(x::text), '' order by x.id),'')) from public.members x;
commit;
