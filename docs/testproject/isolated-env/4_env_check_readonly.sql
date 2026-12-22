-- 環境確認（只讀）：在「獨立 Free 測試專案」每一步前後各跑一次，結果貼進點驗表。不改任何資料。
-- 任何一列的 ok 是 false → 停下，不要往下做（見 README「失敗即停」）。
select '1 沒有真實會員（只允許 zz- 假資料）' 項目, count(*)::text 值, count(*)=0 ok from public.members where id not like 'zz-%'
union all select '2 沒有真實員工', count(*)::text, count(*)=0 from public.employees where id not like 'zz-%'
union all select '3 沒有真實票券', count(*)::text, count(*)=0 from public.member_tickets where id not like 'zz-%'
union all select '4 沒有真實預約／交易', (select count(*) from public.bookings where id not like 'zz-%')::text||' / '||(select count(*) from public.purchases)::text,
                 (select count(*) from public.bookings where id not like 'zz-%')=0 and (select count(*) from public.purchases)=0
union all select '5 沒有排程工作（不會呼叫 LINE、發票、提醒；沒開 pg_cron 也算通過）',
  coalesce(x.n::text,'未開 pg_cron'), coalesce(x.n,0)=0
  from (select case when to_regclass('cron.job') is not null
          then (xpath('/row/c/text()', query_to_xml('select count(*) c from cron.job', false, true, '')))[1]::text::int end n) x
union all select '6 沒有存任何金鑰（vault）', count(*)::text, count(*)=0 from vault.secrets
union all select '7 登入帳號只有 zz 測試帳號', count(*)::text, count(*)=0 from auth.users
   where email not in ('zzadmin@staff.yugym.local','zzmgr@staff.yugym.local','zzcoach@staff.yugym.local','zzdesk@staff.yugym.local','0900000001@member.yugym.local')
union all select '8 Postgres 主版本 17', current_setting('server_version'), current_setting('server_version') like '17.%';
-- 另外在新專案後台人工確認（SQL 看不到）：Edge Functions 頁是空的；Authentication → Providers 沒有設定 LINE；Settings → API 沒有自訂網域。
