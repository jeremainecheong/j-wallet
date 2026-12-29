#!/usr/bin/env bash
# Kill one service after another while payments run, and measure how long people
# notice and whether anything confirmed is lost. Needs the stack, started by
# test/stress/stack.sh with RATE_LIMIT_PER_SECOND=100000 (test/README.md).
#
#   test/recovery/kill_drill.sh [REPORT.json]
#
# STACK is the command that restarts a service, if yours run elsewhere.
set -euo pipefail
cd "$(dirname "$0")/../.."

export RATE_LIMIT_PER_SECOND=100000
stack="${STACK:-$PWD/test/stress/stack.sh}"
container() { docker ps -q --filter "label=com.docker.compose.service=$1" | head -n 1; }
db="$(container cockroach)"
redis="$(container redis)"
if [[ -z "${db}" || -z "${redis}" ]]; then
  echo "CockroachDB and Redis must run under Compose" >&2
  exit 1
fi
report=()
if [[ -n "${1:-}" ]]; then report=(--json "$(realpath "$1")"); fi

cd python
uv run jwallet-loadgen steady --rate 30 --duration 80 --threads 400 "${report[@]}" \
  --event "10:${stack} core" \
  --event "25:${stack} edge" \
  --event "40:docker restart -t 0 ${redis}" \
  --event "55:docker kill ${db}; docker start ${db}"
