#!/usr/bin/env bash
# One database over three regions, a copy of core in each, and what happens when a region is lost.
#
#   test/regions/run.sh up                     three simulated regions on this machine (6 min)
#   test/regions/run.sh speed [REPORT.json]    what the distance costs a payment
#   test/regions/run.sh lose [REPORT.json]     lose each region while customers pay
#   test/regions/run.sh torture                break regions, cables and clocks at random, and judge every answer (needs root)
#   test/regions/run.sh down                   stop them and delete the database
#
# Needs Docker and uv. REGIONS_COMPOSE names one more Compose file, for a core that is built in another way.
set -euo pipefail
cd "$(dirname "$0")/../.."

compose=(docker compose -f deploy/compose/docker-compose.regions.yml)
[[ -z "${REGIONS_COMPOSE:-}" ]] || compose+=(-f "${REGIONS_COMPOSE}")
regions=(singapore kuala-lumpur jakarta)
servers=(sg-1 sg-2 kl-1 kl-2 jkt-1 jkt-2)
cores=(core-sg core-kl core-jkt)
one_by_one='postgresql://root@127.0.0.1:26361/jwallet?sslmode=disable,postgresql://root@127.0.0.1:26362/jwallet?sslmode=disable,postgresql://root@127.0.0.1:26363/jwallet?sslmode=disable'
any_of_them='postgresql://root@127.0.0.1:26361,127.0.0.1:26362,127.0.0.1:26363/jwallet?sslmode=disable'
export CORE_TOKEN_LOADGEN="${CORE_TOKEN_LOADGEN:-local-only-loadgen-caller-token}"
sql() { "${compose[@]}" exec -T sg-1 ./cockroach sql --insecure --format=tsv "$@"; }

settled() { # every row in all three regions, and led from Singapore
  echo "waiting until every copy is where it belongs"
  until [[ "$(sql < db/regions_check.sql 2>/dev/null | tail -n 1)" == $'0\t0' ]]; do sleep 2; done
}

up() {
  [[ -n "${REGIONS_COMPOSE:-}" ]] || "${compose[@]}" build core-sg
  "${compose[@]}" up -d "${regions[@]}"
  # The tables are made while there is only Singapore, as in a business that grows into more regions. Each of the
  # thousands of small steps would otherwise wait for a trip abroad, and take ten times as long.
  "${compose[@]}" up -d sg-1
  until [[ "$("${compose[@]}" exec -T sg-1 ./cockroach init --insecure 2>&1)" =~ successfully|already\ been ]]; do sleep 1; done
  until sql -e "SELECT 1" >/dev/null 2>&1; do sleep 1; done
  export COCKROACH_EXEC="${compose[*]} exec -T sg-1"
  db/migrate.sh
  db/migrate.sh seeds
  "${compose[@]}" up -d "${servers[@]}"
  until [[ "$(sql -e "SELECT sum(array_length(zones, 1)) FROM [SHOW REGIONS FROM CLUSTER]" | tail -n 1)" == "${#servers[@]}" ]]; do sleep 1; done
  sql < db/regions.sql
  settled
  "${compose[@]}" up -d "${cores[@]}"
}

speed() { # the same payments on the same servers, in turns: as far apart as they are, and all in one place
  local report="${1:-}" round apart customers
  trap '"${compose[@]}" kill --signal USR2 "${regions[@]}" >/dev/null 2>&1' EXIT
  for customers in 1 32; do
    for round in $(seq "${ROUNDS:-3}"); do
      for apart in yes no; do
        if [[ "${apart}" == yes ]]; then "${compose[@]}" kill --signal USR2 "${regions[@]}"; else "${compose[@]}" kill --signal HUP "${regions[@]}"; fi 2>/dev/null
        echo "${customers} at a time, round ${round}, apart: ${apart}"
        (cd python && uv run jwallet-loadgen run --scenarios ready-orders --threads "${customers}" --duration "${DURATION:-15}" --orders $((500 + 80 * customers)) \
          --no-probe --target 127.0.0.1:50161 --db "${any_of_them}" ${report:+--json "${report%.json}-${customers}-${round}-apart-${apart}.json"}) | grep '^| '
      done
    done
  done
}

lose() {
  (cd python && uv run jwallet-loadgen regions --cases "${CASES:-jakarta,kuala-lumpur,singapore,cut,two}" --rate "${RATE:-20}" \
    --away "${AWAY:-30}" --db "${one_by_one}" ${1:+--json "$1" --timeline "${1%.json}-timeline.json"})
}

torture() {
  # As root, for one-way cuts and the servers' clocks, but with this user's uv and environment.
  local root=(); [[ $EUID == 0 ]] || root=(sudo -E env "PATH=$PATH")
  (cd python && "${root[@]}" uv run jwallet-loadgen torture --regions --target 127.0.0.1:50161,127.0.0.1:50162,127.0.0.1:50163 \
    --db "${any_of_them}" --break "${BREAK:-all}" --duration "${DURATION:-120}" --seeds "${SEED:-}" ${RUSH:+--rush} "$@")
}

case "${1:-}" in
  up | torture) "$@" ;;
  speed | lose) "$1" ${2:+"$(realpath "$2")"} ;;
  down) "${compose[@]}" down -v ;;
  *) sed -n '2,/^set/p' "$0" | sed -e '/^set/d' -e 's/^# \{0,1\}//'; exit 1 ;;
esac
