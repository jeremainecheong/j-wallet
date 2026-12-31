#!/usr/bin/env bash
# Break the way sales get into ClickHouse, piece by piece, while customers pay and shops read their reports.
# No report may miss a confirmed sale or show one that never was, whoever is down (test/reports/judge.rb).
# Needs `make up migrate seed` and Ruby's gems for ruby/core. Takes two minutes.
#
#   test/reports/drill.sh
#
#   RUBY   how to run something in ruby/core, if Ruby is elsewhere, such as "docker exec -w /app/ruby/core NAME"
#   ROOT   where this repository is for that Ruby (default: here)
set -euo pipefail
cd "$(dirname "$0")/../.."

here="${PWD}"
root="${ROOT:-${here}}"
in_core() { if [[ -n "${RUBY:-}" ]]; then ${RUBY} "$@"; else (cd ruby/core && "$@"); fi; }
compose=(docker compose -f deploy/compose/docker-compose.yml)
sql() { "${compose[@]}" exec -T cockroach ./cockroach sql --insecure -d jwallet --format=tsv -e "$1" >/dev/null; }
# stack.sh gives every process the settings of the local stack.
feed() { in_core "${root}/test/stress/stack.sh" "$@" >/dev/null; }

trap 'feed --kill reports-feed; "${compose[@]}" up -d --wait clickhouse kafka >/dev/null 2>&1' EXIT
feed reports-feed
sleep 5

{
  say() { echo "  ${SECONDS} s: $1"; }
  SECONDS=0
  sleep 9; say "the feed is killed, and started again 3 s later"
  feed --kill reports-feed; sleep 3; feed reports-feed
  sleep 7; say "ClickHouse is killed, and started again 4 s later"
  "${compose[@]}" kill clickhouse >/dev/null 2>&1; sleep 4; "${compose[@]}" up -d --wait clickhouse >/dev/null 2>&1
  sleep 7; say "Kafka is killed, and started again"
  "${compose[@]}" kill kafka >/dev/null 2>&1; "${compose[@]}" up -d --wait kafka >/dev/null 2>&1
  sleep 7; say "somebody cancels the changefeed"
  sql "CANCEL JOBS (SELECT job_id FROM [SHOW CHANGEFEED JOBS] WHERE sink_uri = 'external://journals_topic' AND status = 'running')"
  sleep 13; say "everything in ClickHouse is lost"
  "${compose[@]}" exec -T clickhouse clickhouse-client -u jwallet --password "${CLICKHOUSE_PASSWORD:-local-only}" -q \
    "SELECT concat('DROP DATABASE ', name, ' SYNC;') FROM system.databases WHERE startsWith(name, 'jwallet_reports_') FORMAT TSVRaw" |
    "${compose[@]}" exec -T clickhouse clickhouse-client -u jwallet --password "${CLICKHOUSE_PASSWORD:-local-only}" -n
} &
breaking=$!
result=0
in_core "${root}/test/stress/stack.sh" --run bundle exec ruby "${root}/test/reports/judge.rb" "${DURATION:-110}" || result=$?
wait "${breaking}" || result=1
exit "${result}"
