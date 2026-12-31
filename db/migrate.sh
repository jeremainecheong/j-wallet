#!/usr/bin/env bash
# Applies db/migrations/*.sql in order, once each, recording them in
# public.schema_migrations. Runs inside the CockroachDB container so the only
# dependency is Docker. Usage: db/migrate.sh [migrations|seeds]
#   PENDING_ONLY=1  print the paths of files not applied yet, and apply nothing
#   TWICE=1         apply each new file twice, to show that a run cut off halfway can be
#                   repeated (make check-migrations)
#
#   COCKROACH_EXEC      how to run a command beside the database, if it is not the one of Compose
#   COCKROACH_SECURITY  set but empty: that database asks who you are (Kubernetes)
#
# Two runs at the same time are safe: the second waits for the first, and gives up after
# LOCK_WAIT seconds (default 900). A run that dies leaves its lock behind for two minutes.
set -euo pipefail

kind="${1:-migrations}"
dir="$(cd "$(dirname "$0")" && pwd)/${kind}"
compose=(docker compose -f "$(dirname "$0")/../deploy/compose/docker-compose.yml")
sql() {
  if [[ -n "${COCKROACH_EXEC:-}" ]]; then
    # shellcheck disable=SC2086 # a command prefix, split on purpose
    ${COCKROACH_EXEC} ./cockroach sql ${COCKROACH_SECURITY---insecure} "$@"
  else
    "${compose[@]}" exec -T cockroach ./cockroach sql --insecure "$@"
  fi
}
ask() { sql --format=tsv -e "$1" </dev/null | tail -n +2; }

sql -e "CREATE DATABASE IF NOT EXISTS jwallet;
        CREATE TABLE IF NOT EXISTS jwallet.public.schema_migrations (
          name STRING PRIMARY KEY, applied_at TIMESTAMPTZ NOT NULL DEFAULT now());
        CREATE TABLE IF NOT EXISTS jwallet.public.schema_lock (
          id INT PRIMARY KEY CHECK (id = 1), holder STRING NOT NULL, until TIMESTAMPTZ NOT NULL);" </dev/null >&2

pending() {
  local applied file
  applied="$(ask "SELECT name FROM jwallet.public.schema_migrations")"
  for file in "${dir}"/*.sql; do
    grep -qxF "${kind}/$(basename "${file}")" <<<"${applied}" || echo "${file}"
  done
}

if [[ -n "${PENDING_ONLY:-}" ]]; then
  pending
  exit 0
fi

# Holding the lock means having the row with a time in the future; hold() also renews it.
holder="$(hostname):$$:${RANDOM}"
hold() {
  ask "INSERT INTO jwallet.public.schema_lock AS l (id, holder, until) VALUES (1, '${holder}', now() + '2 minutes')
       ON CONFLICT (id) DO UPDATE SET holder = excluded.holder, until = excluded.until
       WHERE l.holder = excluded.holder OR l.until < now() RETURNING holder;"
}
release() {
  [[ -z "${renewing:-}" ]] || kill "${renewing}" 2>/dev/null || true
  ask "DELETE FROM jwallet.public.schema_lock WHERE holder = '${holder}'" >/dev/null || true
}

deadline=$((SECONDS + ${LOCK_WAIT:-900}))
until [[ "$(hold)" == "${holder}" ]]; do
  ((SECONDS < deadline)) || { echo "another run is still changing the database; try again later" >&2; exit 1; }
  [[ -n "${told:-}" ]] || echo "waiting for another run to finish" >&2
  told=1
  sleep 2
done
trap release EXIT
trap 'exit 130' INT TERM
# An index on a large table takes longer than the lock lasts.
(while sleep 40; do hold || true; done) >/dev/null 2>&1 </dev/null &
renewing=$!

pending | while read -r file; do
  name="${kind}/$(basename "${file}")"
  echo "applying ${name}"
  for _ in 1 ${TWICE:+2}; do sql < "${file}"; done
  sql -e "INSERT INTO jwallet.public.schema_migrations (name) VALUES ('${name}');" </dev/null
done
echo "${kind} up to date"
