#!/usr/bin/env bash
# Tries a new version of core on what the running one is being asked right now, before it takes over.
#
#   deploy/shadow/try.sh NEW_IMAGE [OLD_IMAGE]        OLD_IMAGE: that of the running core
#
# Makes two copies of the running database, puts the running version on one and the new version, with its
# migrations, on the other, asks both whatever the running core is asked, and compares every answer and then
# every table. Ends with 0 when they give the same answers, 1 when they do not, 3 when nobody can say (too few
# requests, or some were missed). Nothing it does can reach a customer: the copies live in memory, on a network
# without a way out, and are gone afterwards.
#
#   LIVE_CORE, LIVE_DB   containers of the running core and database (default: those of Docker Compose)
#   SHADOW_SECONDS       how long, once the copies are up (180). SHADOW_ENOUGH=N stops after N answers,
#                        SHADOW_UNTIL_DIFFERENT=1 at the first that differs
#   SHADOW_REPORT        where to put the whole report (JSON)
#   SHADOW_STORE         memory for each copy (2GiB)
#   SHADOW_KEEP=DIR      keep the copy and the requests, which hold personal data; SHADOW_FROM=DIR tries another
#                        version on them, and needs nothing running (test/shadow/mistakes.sh)
#   SHADOW_MIGRATIONS    the new version's db folder (that of this checkout)
#   NEW_ENV              a file with settings that only the new version has, NAME=value on each line
#   NEW_MOUNT            a file or folder to lay over the new image, FROM:TO:ro
#   NEW_COMMAND          what to start in the new image instead of bin/core
#
# The running core needs CORE_TOKEN_SHADOW, and a version that has a tape (docs/architecture/0031).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

new_image="${1:?usage: try.sh NEW_IMAGE [OLD_IMAGE]}"
service() { docker ps -q --filter "label=com.docker.compose.service=$1" | head -n 1; }
from="${SHADOW_FROM:-}"
if [[ -n "${from}" ]]; then
  from="$(realpath "${from}")" live_core="" live_db="" old_image="${2:-$(cat "${from}/image")}"
else
  live_core="${LIVE_CORE:-$(service core)}" live_db="${LIVE_DB:-$(service cockroach)}"
  [[ -n "${live_core}" && -n "${live_db}" ]] || { echo "nothing is running to compare with; set LIVE_CORE and LIVE_DB" >&2; exit 3; }
  old_image="${2:-$(docker inspect -f '{{.Image}}' "${live_core}")}"
fi

for image in "${old_image}" "${new_image}"; do
  docker image inspect "${image}" >/dev/null 2>&1 || { echo "NO VERDICT: the image ${image} is gone. Docker forgets one that lost its name, so give it another before you build" >&2; exit 3; }
done

name="jwallet-shadow-$$"
work="$(mktemp -d)"
chmod 755 "${work}"
containers=()
log() { echo "==> $(date +%H:%M:%S) $*"; }
fail() { echo "NO VERDICT: $*" >&2; exit 3; }
different=""
refuse() { echo "NOT READY. $*" >&2; different=1; exit 1; }
# shellcheck disable=SC2329 # the trap calls it
clean() {
  local status=$? one
  # Whoever started this may be gone, and the copies must go all the same.
  trap '' PIPE; set +e
  # Whatever went wrong here says nothing about the new version.
  if [[ -n "${different}" ]]; then status=1; elif [[ ${status} != 0 ]]; then
    status=3
    for one in "${containers[@]}"; do
      [[ "${one}" == *-db ]] || { echo "--- the last lines of ${one}"; docker logs --tail 15 "${one}" 2>&1 | cut -c1-400; } >&2
    done
  fi
  [[ -z "${containers[*]}" ]] || docker rm -fv "${containers[@]}" >/dev/null 2>&1
  docker network rm "${name}" >/dev/null 2>&1 || true
  [[ -z "${live_db}" ]] || docker exec "${live_db}" sh -c 'rm -rf "$1" "$2"' - "/cockroach/cockroach-data/extern/${name}" "/extern/${name}" || true
  rm -rf "${work}"
  exit "${status}"
}
trap clean EXIT
trap 'exit 130' INT TERM

setting() { docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "${live_core}" | sed -n "s/^$1=//p" | head -n 1; }
sql() { docker exec -i "$1" ./cockroach sql --insecure -d jwallet --format=tsv -e "$2"; }
# Below everything that serves customers, when there is not enough processor time for all.
start() { local one="${name}-$1"; shift; containers+=("${one}"); docker run -d --name "${one}" --cpu-shares 128 "$@" >/dev/null; }

token=""
[[ -n "${from}" ]] || token="$(setting CORE_TOKEN_SHADOW)"
[[ -n "${from}${token}" ]] || fail "the running core has no CORE_TOKEN_SHADOW"
key="$(openssl rand -hex 32)"
umask 077
# The copies' own tokens: no token of the running services works there, and none of these works here.
# They do not get ClickHouse either: it holds the sales of the running books, not those of a copy.
printf 'CORE_TOKEN_%s=%s\n' EDGE_API "${key}e" ORCHESTRATOR "${key}o" LOADGEN "${key}l" >"${work}/tokens"
{ if [[ -n "${from}" ]]; then cat "${from}/settings"; else docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "${live_core}"; fi |
    grep -vE '^(PATH|HOME|DATABASE_URL|SECOND_DATABASE_URL|CORE_TOKEN_[A-Z_]+|CORE_GRPC_PORT|SERVICE|STRIPE_SECRET_KEY|STRIPE_WEBHOOK_SECRET|RESEND_API_KEY|SMTP_URL|CLICKHOUSE_[A-Z_]+|GEM_HOME|BUNDLE_[A-Z_]+|RUBY_[A-Z_0-9]+|LANG)=' || true
  cat "${work}/tokens"; } >"${work}/old.env"
cat "${work}/old.env" "${NEW_ENV:-/dev/null}" >"${work}/new.env"
live_network=bridge live_address=/tape
if [[ -z "${from}" ]]; then
  live_network="$(docker inspect -f '{{range $name, $_ := .NetworkSettings.Networks}}{{println $name}}{{end}}' "${live_core}" | head -n 1)"
  port="$(setting CORE_GRPC_PORT)"
  if [[ "${live_network}" == host ]]; then live_address="${LIVE_ADDRESS:-host.docker.internal:${port:-50051}}"; live_network=bridge
  else live_address="${LIVE_ADDRESS:-$(docker inspect -f '{{.Name}}' "${live_core}" | tr -d /):${port:-50051}}"; fi
fi

# One that was killed outright, or lost its machine, could not clean up after itself.
if [[ -n "${live_db}" && -z "$(docker ps -q --filter name=jwallet-shadow-)" ]]; then
  docker exec "${live_db}" sh -c 'rm -rf /cockroach/cockroach-data/extern/jwallet-shadow-* /extern/jwallet-shadow-*' || true
fi
[[ -n "${from}" ]] || log "recording what the running core is asked"
docker network create --internal "${name}" >/dev/null
mkdir "${work}/out" "${work}/copy"
chmod 777 "${work}/out"
{ cat "${work}/tokens"; echo "CORE_TOKEN_SHADOW=${token}"; } >"${work}/trial.env"
start trial --network "${live_network}" --add-host host.docker.internal:host-gateway --env-file "${work}/trial.env" \
  -e SHADOW_LIVE="${live_address}" -e SHADOW_BEGIN=/out/begin -e SHADOW_REPORT=/out/report.json \
  -e SHADOW_OLD="${name}-old:50051" -e SHADOW_NEW="${name}-new:50051" \
  -e SHADOW_OLD_DB="postgresql://root@${name}-old-db:26257/jwallet?sslmode=disable" \
  -e SHADOW_NEW_DB="postgresql://root@${name}-new-db:26257/jwallet?sslmode=disable" \
  -e SHADOW_SECONDS="${SHADOW_SECONDS:-180}" -e SHADOW_ENOUGH="${SHADOW_ENOUGH:-0}" -e SHADOW_UNTIL_DIFFERENT="${SHADOW_UNTIL_DIFFERENT:-}" -e SHADOW_WORKERS="${SHADOW_WORKERS:-8}" \
  -e SHADOW_EXPECTED=/expected.yml -v "${PWD}/deploy/shadow/expected.yml:/expected.yml:ro" -v "${work}/out:/out" \
  ${from:+-v "${from}/tape:/tape:ro"} ${SHADOW_KEEP:+-e SHADOW_KEEP=/out/tape} \
  "${new_image}" bin/shadow
docker network connect "${name}" "${name}-trial"
for _ in $(seq 120); do
  [[ "$(docker logs "${name}-trial" 2>&1)" == *recording* ]] && break
  [[ "$(docker inspect -f '{{.State.Running}}' "${name}-trial")" == true ]] || fail "the running core's tape cannot be read"
  sleep 0.5
done

log "copying the database"
if [[ -n "${from}" ]]; then
  copy="${from}/copy" moment="$(cat "${from}/moment")" image="$(cat "${from}/database")"
else
  copy="${work}/copy" moment="$(sql "${live_db}" "SELECT cluster_logical_timestamp()::STRING" | tail -n 1)"
  image="$(docker inspect -f '{{.Config.Image}}' "${live_db}")"
  sql "${live_db}" "BACKUP INTO 'nodelocal://1/${name}' AS OF SYSTEM TIME '${moment}'" >/dev/null
  docker cp -q "${live_db}:/cockroach/cockroach-data/extern/${name}" "${copy}/live" 2>/dev/null ||
    docker cp -q "${live_db}:/extern/${name}" "${copy}/live"
  chmod -R a+rX "${copy}"
fi
restore() {
  local db="${name}-$1-db"
  until docker exec "${db}" ./cockroach sql --insecure -e "SELECT 1" >/dev/null 2>&1; do sleep 0.3; done
  docker exec "${db}" ./cockroach sql --insecure -e "RESTORE FROM LATEST IN 'nodelocal://1/live'" >/dev/null
  # Feeds to Kafka came along. They would reach nobody, and would only try.
  docker exec "${db}" ./cockroach sql --insecure -e "CANCEL JOBS (SELECT job_id FROM [SHOW CHANGEFEED JOBS] WHERE status IN ('running', 'pending', 'paused'));
    PAUSE SCHEDULES (SELECT id FROM [SHOW SCHEDULES] WHERE label LIKE 'row-level-ttl%')" >/dev/null
  if [[ "$1" == new ]]; then
    touch "${work}/migrating"
    export COCKROACH_EXEC="docker exec -i ${db}"
    "${migrations}/migrate.sh" migrations && "${migrations}/migrate.sh" seeds && rm "${work}/migrating"
  fi
}
migrations="${SHADOW_MIGRATIONS:-db}"
jobs=()
for side in old new; do
  start "${side}-db" --network "${name}" -v "${copy}:/extern:ro" "${image}" start-single-node --insecure \
    --store="type=mem,size=${SHADOW_STORE:-2GiB}" --external-io-dir=/extern --cache=256MiB --max-sql-memory=256MiB
  restore "${side}" >"${work}/${side}.log" 2>&1 & jobs+=($!)
done
for i in 0 1; do
  wait "${jobs[i]}" || { cat "${work}"/old.log "${work}"/new.log >&2; [[ ! -e "${work}/migrating" ]] || refuse "The new version's migrations fail on a copy of the real data."; fail "the copy could not be made"; }
done
grep -h "^applying" "${work}/new.log" || true

log "starting both versions"
for side in old new; do
  start_with=("${old_image}" bin/core) mount=()
  if [[ "${side}" == new ]]; then
    read -ra start_with <<<"${new_image} ${NEW_COMMAND:-bin/core}"
    [[ -z "${NEW_MOUNT:-}" ]] || mount=(-v "${NEW_MOUNT}")
  fi
  start "${side}" --network "${name}" --env-file "${work}/${side}.env" "${mount[@]}" \
    -e DATABASE_URL="postgresql://ruby_core@${name}-${side}-db:26257/jwallet?sslmode=disable" -e CORE_GRPC_PORT=50051 "${start_with[@]}"
done
for side in old new; do
  for _ in $(seq 120); do
    docker exec "${name}-${side}" ruby -rsocket -e "TCPSocket.new('127.0.0.1', 50051).close" >/dev/null 2>&1 && continue 2
    [[ "$(docker inspect -f '{{.State.Running}}' "${name}-${side}")" == true ]] || break
    sleep 0.5
  done
  docker logs --tail 20 "${name}-${side}" >&2
  [[ "${side}" == old ]] && fail "the running version does not start on a copy"
  refuse "The new version does not start on a copy of the real data."
done
echo "${moment%%.*}" >"${work}/out/begin.new"
chmod 644 "${work}/out/begin.new"
mv "${work}/out/begin.new" "${work}/out/begin"

log "asking both what the running core is asked"
docker logs -f --since 1s "${name}-trial" 2>&1 | grep --line-buffered -v ' recording$' & # so that a signal is heard at once
wait $! || true
status="$(docker wait "${name}-trial")"
if [[ -n "${SHADOW_REPORT:-}" && -s "${work}/out/report.json" ]]; then cat "${work}/out/report.json" >"${SHADOW_REPORT}"; fi
if [[ -n "${SHADOW_KEEP:-}" && "${status}" != 1 ]]; then
  mkdir -p "${SHADOW_KEEP}"
  cp -R "${work}/copy" "${work}/out/tape" "${SHADOW_KEEP}/"
  cp "${work}/old.env" "${SHADOW_KEEP}/settings"
  echo "${moment}" >"${SHADOW_KEEP}/moment"; echo "${image}" >"${SHADOW_KEEP}/database"; echo "${old_image}" >"${SHADOW_KEEP}/image"
  chmod -R a+rX "${SHADOW_KEEP}/copy" "${SHADOW_KEEP}/tape"
fi
case "${status}" in
  0) exit 0 ;;
  10) different=1; exit 1 ;;
  *) exit 3 ;; # too few answers, or a mistake in the trial itself
esac
