#!/bin/bash
# 點驗用：建一個乾淨的本機資料庫 closure_ui（骨架＋migration＋假資料＋兩場店休，都還沒展延）
set -e
H=${PGHOST:-/tmp}; P=${PGPORT:-55432}; U=${PGUSER:-postgres}; DB=closure_ui
D=$(cd "$(dirname "$0")" && pwd)
psql -h $H -p $P -U $U -d postgres -qc "drop database if exists $DB" -c "create database $DB" >/dev/null 2>&1
q(){ psql -h $H -p $P -U $U -d $DB -v ON_ERROR_STOP=1 -q "$@"; }
q -f "$D/stubs.sql" >/dev/null 2>&1; q -f "$D/../../migrations/20261221_closure_extension.sql" >/dev/null 2>&1; q -f "$D/fixtures.sql" >/dev/null
q -c "select fn_closure_backfill_marks()" >/dev/null
q -c "select set_config('test.uid',(select auth_id::text from employees where id='zz-mgr'),false);
      select fn_closure_save(null,'planned','員工旅遊','2027-01-10','2027-01-13');
      select fn_closure_save(null,'planned','測試第二場','2027-01-18','2027-01-18');" >/dev/null
echo ready
