-- 只給測試庫：把 install_test.sql、sync_round3_test.sql、sync_round4_test.sql 改的東西放回原樣
-- （拿掉觸發器、fn_create_booking 回到原本 12 參數的定義、會員新增／會員換場地回到測試庫原本的版本）。
do $t$
declare d text;
begin
  if (select md5(system_identifier::text) from pg_control_system())<>'dd3f15b319b142c234259b5746560bc2' then raise exception 'TEST_ONLY'; end if;
  select def into d from public._vwh_backup where k='fn_create_booking';
  if d is null then raise exception 'NO_BACKUP'; end if;
  -- 第三輪換掉的兩支（sync_round3_test.sql 存的備份；簽名沒變，CREATE OR REPLACE 直接蓋回去）
  for d in select def from public._vwh_backup where k in ('fn_member_self_book','fn_member_self_venue') loop
    execute d;
  end loop;
  select def into d from public._vwh_backup where k='fn_create_booking';
  execute 'drop trigger if exists trg_bookings_venue_whole_hour on public.bookings';
  execute 'drop function if exists public.fn_bookings_venue_whole_hour()';
  execute 'drop function if exists public.fn_venue_unit_norm(text)';   -- 第四輪
  execute 'drop function if exists public.fn_create_booking(text,text,text,text,date,text,integer,text,text,text,text,text,text)';
  execute d;
  execute 'grant execute on function public.fn_create_booking(text,text,text,text,date,text,integer,text,text,text,text,text) to anon, authenticated, service_role';
  execute 'drop table public._vwh_backup';
end $t$;
