#!/usr/bin/env bash
# Runs every migration + about 45 role, permission and business-rule checks against a throwaway local Postgres 16.
# Usage: ROOT=path/to/supabase PGHOST=/tmp PGPORT=5433 bash run_tests.sh
ROOT=${ROOT:-$(cd "$(dirname "$0")/.." && pwd)}
P="psql -U ${PGUSER:-postgres} -v ON_ERROR_STOP=1 -q"
$P -c 'drop database if exists alp' -c 'create database alp' >/dev/null && $P -d alp -f $ROOT/tests/00_local_supabase_stub.sql
for f in $ROOT/migrations/*.sql; do if [[ $f == *jobs* ]]; then grep -v -e 'pg_cron' -e 'cron.schedule' $f > /tmp/jobs.sql; $P -d alp -f /tmp/jobs.sql || exit 1; else $P -d alp -f $f || exit 1; fi; done
$P -d alp -f $ROOT/seed.sql >/dev/null && $P -d alp -f $ROOT/tests/01_test_users.sql >/dev/null
psql -U ${PGUSER:-postgres} -d alp -f $ROOT/tests/02_role_scenarios.sql 2>&1 | grep -E 'ok|FAIL|ERROR' | sed 's/^psql:scen.sql:[0-9]*: //'
