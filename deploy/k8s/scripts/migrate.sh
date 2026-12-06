#!/usr/bin/env bash
# Applies migrations, seeds and changefeeds inside cockroach-0, reusing
# db/migrate.sh. Safe to run any number of times.
source "$(dirname "$0")/lib.sh"
kc rollout status statefulset/cockroach --timeout=300s
export COCKROACH_EXEC="${KUBECTL[*]} -n ${NAMESPACE} exec -i cockroach-0 -c cockroach --"
"${REPO_ROOT}/db/migrate.sh" migrations
"${REPO_ROOT}/db/migrate.sh" seeds

sql() { kc exec -i cockroach-0 -c cockroach -- ./cockroach sql --insecure "$@"; }
running=$(sql --format=tsv -e "SELECT count(*) FROM [SHOW CHANGEFEED JOBS] WHERE status = 'running';" | tail -n 1)
if [[ "${running}" == "0" ]]; then
  sql < "${REPO_ROOT}/db/changefeeds.sql"
  echo "changefeeds created"
else
  echo "changefeeds already running"
fi
