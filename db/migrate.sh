#!/usr/bin/env bash
# Applies db/migrations/*.sql in order, once each, recording them in
# public.schema_migrations. Runs inside the CockroachDB container so the only
# dependency is Docker. Usage: db/migrate.sh [migrations|seeds]
#   PENDING_ONLY=1  print the paths of files not applied yet, and apply nothing
set -euo pipefail

kind="${1:-migrations}"
dir="$(cd "$(dirname "$0")" && pwd)/${kind}"
compose=(docker compose -f "$(dirname "$0")/../deploy/compose/docker-compose.yml")
sql() {
  if [[ -n "${COCKROACH_EXEC:-}" ]]; then
    # shellcheck disable=SC2086 # a command prefix, split on purpose
    ${COCKROACH_EXEC} ./cockroach sql --insecure "$@"
  else
    "${compose[@]}" exec -T cockroach ./cockroach sql --insecure "$@"
  fi
}

sql -e "CREATE DATABASE IF NOT EXISTS jwallet;
        CREATE TABLE IF NOT EXISTS jwallet.public.schema_migrations (
          name STRING PRIMARY KEY, applied_at TIMESTAMPTZ NOT NULL DEFAULT now());" >&2

for file in "${dir}"/*.sql; do
  name="${kind}/$(basename "${file}")"
  applied=$(sql --format=tsv -e "SELECT count(*) FROM jwallet.public.schema_migrations WHERE name = '${name}';" | tail -n 1)
  if [[ "${applied}" == "0" ]]; then
    if [[ -n "${PENDING_ONLY:-}" ]]; then echo "${file}"; continue; fi
    echo "applying ${name}"
    sql < "${file}"
    sql -e "INSERT INTO jwallet.public.schema_migrations (name) VALUES ('${name}');"
  fi
done
[[ -n "${PENDING_ONLY:-}" ]] || echo "${kind} up to date"
