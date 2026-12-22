-- 退回 20261222_coach_conflict_guard.sql：拿掉教練衝堂觸發器，回到只有 space_check（fn_create_booking）那一道。
-- 不動任何資料、不動 PR #7 的場地觸發器。
begin;
drop trigger if exists trg_bookings_coach_conflict on public.bookings;
drop function if exists public.fn_bookings_coach_conflict();
commit;
