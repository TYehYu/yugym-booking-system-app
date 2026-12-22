-- 空庫確認（只讀）：新專案建好、還沒匯入任何結構之前，在新專案 SQL Editor 跑一次。不改任何東西。
-- 目的：證明這是一個全新的空專案，裡面沒有任何正式資料、帳號、排程、金鑰或外部連線。
-- 任何一列 ok 是 false → 停下回報，不要匯入。
select '1 Postgres 主版本 17' 項目, current_setting('server_version') 值, current_setting('server_version') like '17.%' ok
union all select '2 public 裡沒有任何資料表', count(*)::text, count(*)=0
  from information_schema.tables where table_schema='public'
union all select '3 沒有本系統的其他 schema（hr08、invlite 等）', coalesce(string_agg(nspname,','),'無'), count(*)=0
  from pg_namespace where nspname in ('hr08','hr08_priv','invlite','room_prep_v2','staff_line_rev','yugym_group_cutover')
union all select '4 沒有任何登入帳號', count(*)::text, count(*)=0 from auth.users
union all select '5 沒有開 pg_cron（不會有排程）', coalesce(max(extversion),'未開'), count(*)=0 from pg_extension where extname='pg_cron'
union all select '6 沒有開 pg_net（資料庫不會對外連線）', coalesce(max(extversion),'未開'), count(*)=0 from pg_extension where extname='pg_net'
union all select '7 沒有存任何金鑰（vault）', count(*)::text, count(*)=0 from vault.secrets
union all select '8 沒有檔案空間（storage bucket）', count(*)::text, count(*)=0 from storage.buckets;
-- 另外在後台人工確認：Edge Functions 頁是空的；Authentication → Providers 沒有設定 LINE；組織 Billing 是 Free Plan（12/22 21:48 已確認）。
