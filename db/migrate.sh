#!/usr/bin/env bash
# Applies db/migrations/*.sql in order, once each, recording them in
# public.schema_migrations. Runs inside the CockroachDB container so the only
# dependency is Docker. Usage: db/migrate.sh [migrations|seeds]
set -euo pipefail

kind="${1:-migrations}"
dir="$(cd "$(dirname "$0")" && pwd)/${kind}"
compose=(docker compose -f "$(dirname "$0")/../deploy/compose/docker-compose.yml")
sql() { "${compose[@]}" exec -T cockroach ./cockroach sql --insecure "$@"; }

sql -e "CREATE DATABASE IF NOT EXISTS jwallet;
        CREATE TABLE IF NOT EXISTS jwallet.public.schema_migrations (
          name STRING PRIMARY KEY, applied_at TIMESTAMPTZ NOT NULL DEFAULT now());"

for file in "${dir}"/*.sql; do
  name="${kind}/$(basename "${file}")"
  applied=$(sql --format=tsv -e "SELECT count(*) FROM jwallet.public.schema_migrations WHERE name = '${name}';" | tail -n 1)
  if [[ "${applied}" == "0" ]]; then
    echo "applying ${name}"
    sql < "${file}"
    sql -e "INSERT INTO jwallet.public.schema_migrations (name) VALUES ('${name}');"
  fi
done
echo "${kind} up to date"
