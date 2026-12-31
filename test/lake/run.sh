#!/usr/bin/env bash
# The tests of the data lake against a real database and storage, both thrown away afterwards (make test-lake).
#   test/lake/run.sh [pytest arguments]
#   test/lake/run.sh drill [--rounds N] [--seed N]
# KEEP=1 leaves both running for the next time.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
compose=(docker compose -f "${root}/test/lake/docker-compose.yml")
[[ -n "${KEEP:-}" ]] || trap '"${compose[@]}" down -v >/dev/null 2>&1' EXIT
"${compose[@]}" up -d --wait
export COCKROACH_EXEC="${compose[*]} exec -T cockroach"
"${root}/db/migrate.sh" migrations | tail -1
"${root}/python/lake/bin/jars" "${root}/python/lake/.jars"
cd "${root}/python/lake"
if [[ "${1:-}" == drill ]]; then uv run python "${root}/test/lake/drill.py" "${@:2}"; else LAKE_TESTS=1 uv run pytest "$@"; fi
