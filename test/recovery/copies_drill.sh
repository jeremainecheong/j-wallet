#!/usr/bin/env bash
# Does anyone notice when one copy of something goes away? Runs two copies of core,
# edge_api and the webhook services on a cluster of three database servers, sends
# everyday traffic, and takes copies away one at a time: killed, cut off from the
# network without a word, or stopped politely as in an upgrade.
#
#   test/recovery/copies_drill.sh up               the cluster and the copies (3 min the first time)
#   test/recovery/copies_drill.sh run [REPORT.json]
#   test/recovery/copies_drill.sh torture          break everything at random and judge what every client saw (needs root)
#   test/recovery/copies_drill.sh mistakes         put known mistakes into core and expect torture to notice
#   test/recovery/copies_drill.sh down             stop them and delete the cluster
#
# Needs Kafka and Redis (make up). Uses the ports of test/stress/stack.sh, so that stack
# is replaced; its database is left alone. STACK is the command that starts a service, if yours run elsewhere.
set -euo pipefail
cd "$(dirname "$0")/../.."

compose=(docker compose -f deploy/compose/docker-compose.copies.yml)
stack="${STACK:-$PWD/test/stress/stack.sh}"
servers=172.30.77.11:26257,172.30.77.12:26257,172.30.77.13:26257
services=(core core-2 edge edge-2 dispatcher dispatcher-2 delivery delivery-2)
export RATE_LIMIT_PER_SECOND=100000 ADDRESS_LIMIT_MULTIPLIER=100000
export DATABASE_URL="postgresql://ruby_core@${servers}/jwallet?sslmode=disable"
export DISPATCHER_DATABASE_URL="postgresql://webhook_dispatcher@${servers}/jwallet?sslmode=disable"
export CORE_GRPC_ADDRESS=127.0.0.1:50051,127.0.0.1:50052 CORE_GRPC_ADDR=127.0.0.1:50051,127.0.0.1:50052

up() {
  "${compose[@]}" up -d --wait db-1 db-2 db-3
  export COCKROACH_EXEC="${compose[*]} exec -T db-1"
  sql() { "${compose[@]}" exec -T db-1 ./cockroach sql --insecure --format=tsv "$@"; }
  sql -e "SELECT 1" >/dev/null 2>&1 & # hangs until the cluster exists
  "${compose[@]}" exec -T db-1 ./cockroach init --insecure 2>&1 | grep -v "already been initialized" || true
  wait
  db/migrate.sh
  db/migrate.sh seeds
  if [[ "$(sql -e "SELECT count(*) FROM [SHOW CHANGEFEED JOBS] WHERE status = 'running'" | tail -n 1)" == 0 ]]; then
    sql < db/changefeeds.sql >/dev/null
  fi
  "${stack}" "${services[@]}"
  "${compose[@]}" up -d front
}

run() {
  local report=()
  if [[ -n "${1:-}" ]]; then report=(--json "$(realpath "$1")"); fi
  local db1=jwallet-copies-db-1-1 db2=jwallet-copies-db-2-1 db3=jwallet-copies-db-3-1
  local net=jwallet-copies_copies kafka=jwallet_default
  cd python
  # A server that comes back gets work again only after about 30 seconds, so each one is hit once.
  ADMIN_DATABASE_URL="postgresql://root@${servers}/jwallet?sslmode=disable" \
    CORE_TOKEN_LOADGEN="${CORE_TOKEN_LOADGEN:-local-only-loadgen-caller-token}" \
    uv run jwallet-loadgen steady --edge http://127.0.0.1:3100 --rate 30 --duration "${DURATION:-170}" --threads 400 "${report[@]}" \
    --event "10:${stack} --kill core-2" \
    --event "25:${stack} core-2" \
    --event "35:${stack} --kill edge-2" \
    --event "50:${stack} edge-2" \
    --event "60:docker kill ${db3}" \
    --event "75:docker start ${db3}" \
    --event "100:docker network disconnect -f ${kafka} ${db2}; docker network disconnect -f ${net} ${db2}" \
    --event "125:docker network connect --ip 172.30.77.12 --alias db-2 ${net} ${db2}; docker network connect ${kafka} ${db2}" \
    --event "150:docker stop -t 60 ${db1}; docker start ${db1}"
}

torture() {
  cd python
  # As root, for iptables and the servers' clocks, but with this user's uv and environment.
  local root=(); [[ $EUID == 0 ]] || root=(sudo -E env "PATH=$PATH")
  ADMIN_DATABASE_URL="postgresql://root@${servers}/jwallet?sslmode=disable" \
    CORE_TOKEN_LOADGEN="${CORE_TOKEN_LOADGEN:-local-only-loadgen-caller-token}" \
    "${root[@]}" uv run jwallet-loadgen torture --target 127.0.0.1:50051,127.0.0.1:50052 --stack "${stack}" \
    --break "${BREAK:-all}" --duration "${DURATION:-120}" --seeds "${SEED:-}" ${RUSH:+--rush} "$@"
}

mistakes() {
  CORE_TOKEN_LOADGEN="${CORE_TOKEN_LOADGEN:-local-only-loadgen-caller-token}" STACK="${stack}" test/correctness/sabotage.sh "$@"
}

down() {
  "${stack}" --kill "${services[@]}"
  "${compose[@]}" down -v
}

case "${1:-}" in
  up | run | torture | mistakes | down) "$@" ;;
  *) sed -n '2,/^set/p' "$0" | sed -e '/^set/d' -e 's/^# \{0,1\}//'; exit 1 ;;
esac
