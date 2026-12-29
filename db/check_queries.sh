#!/usr/bin/env bash
# Shows that no query reads a whole table that keeps growing. On a small database such a query is quick, so nothing
# else here notices: refunding an order once read every payment ever made. This runs core's specs on an empty
# database of its own that believes every table has twenty million rows, and lists the queries for which it then
# chose to read all of one. About five minutes; the local stack can stay up.
#
#   RSPEC   how to run rspec in ruby/core, with DATABASE_URL and ADMIN_DATABASE_URL passed on (default: bundle exec rspec)
set -euo pipefail
cd "$(dirname "$0")"

name="jwallet-check-queries-$$"
port="${PORT:-26270}"
image="$(sed -n 's/.*image: \(cockroachdb\/cockroach:[^ ]*\).*/\1/p' ../deploy/compose/docker-compose.yml | head -n 1)"
log="$(mktemp)"
trap 'docker rm -f "${name}" >/dev/null; rm -f "${log}"' EXIT
docker run -d --name "${name}" -p "${port}:26257" "${image}" start-single-node --insecure --store=type=mem,size=2GiB >/dev/null
export COCKROACH_EXEC="docker exec -i ${name}"
sql() { ${COCKROACH_EXEC} ./cockroach sql --insecure -d jwallet --format=tsv "$@"; }
for _ in $(seq 60); do
  ${COCKROACH_EXEC} ./cockroach sql --insecure -e "SELECT 1" >/dev/null 2>&1 && break
  sleep 1
done
for directory in migrations seeds; do
  ./migrate.sh "${directory}" >"${log}" 2>&1 || { grep -A3 ERROR "${log}"; exit 1; }
done

sql -e "SELECT table_schema, table_name, column_name, data_type FROM information_schema.columns JOIN information_schema.tables
        USING (table_schema, table_name) WHERE table_type = 'BASE TABLE' AND table_schema <> 'public'" |
  tail -n +2 | python3 check_queries.py grow | sql >/dev/null

passed=0
export DATABASE_URL="postgresql://ruby_core@localhost:${port}/jwallet?sslmode=disable"
export ADMIN_DATABASE_URL="postgresql://root@localhost:${port}/jwallet?sslmode=disable"
# shellcheck disable=SC2086
(cd ../ruby/core && ${RSPEC:-bundle exec rspec}) || passed=$?

sql -e "SET allow_unsafe_internals = true" -e "
  SELECT DISTINCT regexp_replace(metadata->>'query', '\s+', ' ', 'g') FROM crdb_internal.statement_statistics
   WHERE (metadata->>'fullScan')::BOOL AND metadata->>'stmtType' = 'TypeDML' AND metadata->>'db' = 'jwallet'
     AND app_name NOT LIKE '\$ %' AND metadata->>'query' NOT SIMILAR TO '%(crdb_internal|pg_catalog)%'" |
  tail -n +3 | python3 check_queries.py report
exit "${passed}"
