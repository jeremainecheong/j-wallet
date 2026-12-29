#!/usr/bin/env bash
# Applies migrations, seeds and changefeeds inside cockroach-0, reusing
# db/migrate.sh. Safe to run any number of times.
#   PENDING_ONLY=1  only print the migration files not applied yet
source "$(dirname "$0")/lib.sh"
kc rollout status statefulset/cockroach --timeout=300s >&2
export COCKROACH_EXEC="${KUBECTL[*]} -n ${NAMESPACE} exec -i cockroach-0 -c cockroach --"
"${REPO_ROOT}/db/migrate.sh" migrations
[[ -z "${PENDING_ONLY:-}" ]] || exit 0
"${REPO_ROOT}/db/migrate.sh" seeds

sql() { kc exec -i cockroach-0 -c cockroach -- ./cockroach sql --insecure "$@"; }
running=$(sql --format=tsv -e "SELECT count(*) FROM [SHOW CHANGEFEED JOBS] WHERE status = 'running';" | tail -n 1)
if [[ "${running}" == "0" ]]; then
  sql < "${REPO_ROOT}/db/changefeeds.sql"
  echo "changefeeds created"
else
  echo "changefeeds already running"
fi
