#!/bin/bash
# 本機隔離測試：建一個全新的資料庫，載入骨架＋migration＋假資料，跑驗收；最後再跑一次併發測試。
set -e
H=${PGHOST:-/tmp}; P=${PGPORT:-55432}; U=${PGUSER:-postgres}; DB=closure_test
D=$(cd "$(dirname "$0")" && pwd); M="$D/../../migrations/20261221_closure_extension.sql"
psql -h $H -p $P -U $U -d postgres -qc "drop database if exists $DB" -c "create database $DB" >/dev/null
q(){ psql -h $H -p $P -U $U -d $DB -v ON_ERROR_STOP=1 -q "$@"; }
q -f "$D/stubs.sql" >/dev/null 2>&1 || q -f "$D/stubs.sql"
q -f "$M" >/dev/null
q -f "$D/fixtures.sql" >/dev/null
q -c "select fn_closure_backfill_marks()" >/dev/null   # 遷移時會補一次；假資料是遷移後才放的，所以這裡再補
q -f "$D/checks.sql" 2>&1 | grep -E "PASS|FAIL|ERROR" | sed 's/^psql:[^ ]* //'
bash "$D/concurrency.sh" "$H" "$P" "$U" "$DB"
