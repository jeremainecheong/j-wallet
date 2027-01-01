#!/usr/bin/env bash
# The tests of the data lake against a real database and storage, both thrown away afterwards (make test-lake).
#   test/lake/run.sh [pytest arguments]
#   test/lake/run.sh drill [--rounds N] [--seed N]
#   test/lake/run.sh logins     with a real Vault, and logins to the database that last 45 seconds
# KEEP=1 leaves both running for the next time.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
compose=(docker compose -f "${root}/test/lake/docker-compose.yml")

logins() {
  export WORK=/tmp/jwallet-lake-logins VAULT_LOGIN_SECONDS=45
  trap '"${compose[@]}" down -v >/dev/null 2>&1; "${root}/test/vault/run.sh" down' EXIT
  "${root}/test/vault/run.sh" up
  "${compose[@]}" up -d --wait lake-storage
  docker network connect --alias lake-storage jwallet-login "$("${compose[@]}" ps -q lake-storage)"
  export COCKROACH_EXEC="docker exec -i jwallet-login-db" COCKROACH_SECURITY=
  "${root}/db/migrate.sh" migrations | tail -1
  docker exec jwallet-login-db ./cockroach sql -e "ALTER USER root PASSWORD 'drill'" >/dev/null
  KEY=drill python3 "${root}/test/vault/kubernetes.py" token lake >"${WORK}/lake-token"
  cd "${root}/python/lake"
  VAULT_ADDR=http://localhost:8290 VAULT_TOKEN_FILE="${WORK}/lake-token" LAKE_STORAGE_URL=http://localhost:8390 \
    LAKE_DATABASE_URL="postgresql://nobody@localhost:26457/jwallet?sslmode=disable" \
    uv run python "${root}/test/lake/logins.py" "postgresql://root:drill@localhost:26457/jwallet?sslmode=disable"
}

"${root}/python/lake/bin/jars" "${root}/python/lake/.jars"
if [[ "${1:-}" == logins ]]; then logins; exit; fi
[[ -n "${KEEP:-}" ]] || trap '"${compose[@]}" down -v >/dev/null 2>&1' EXIT
"${compose[@]}" up -d --wait
export COCKROACH_EXEC="${compose[*]} exec -T cockroach"
"${root}/db/migrate.sh" migrations | tail -1
cd "${root}/python/lake"
if [[ "${1:-}" == drill ]]; then uv run python "${root}/test/lake/drill.py" "${@:2}"; else LAKE_TESTS=1 uv run pytest "$@"; fi
