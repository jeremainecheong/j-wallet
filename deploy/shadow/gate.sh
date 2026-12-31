#!/usr/bin/env bash
# Lets a release go on only if the new core answers as the running one does. deploy/oracle/box/release.sh asks twice:
#
#   deploy/shadow/gate.sh keep         before it builds: gives the running image a second name, because Docker forgets
#                                      an image whose name goes to a newer one, and then nothing is left to compare with
#   deploy/shadow/gate.sh NEW_IMAGE    after it built and before anything changed. Ends with 0 to go on
#
#   SHADOW=0             go on without trying, for a change that is meant to answer differently everywhere
#   SHADOW_TRAFFIC=1     made-up customers beside the real ones, where few come by. For test money only: they open
#                        shops and buy things
#
# The settings of try.sh work here too. A release that cannot be tried goes on and says why: the first one, one that
# leaves core as it is, one over a version from before the tape, and one on a server without room for two copies.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

before=jwallet/core:before
core="${LIVE_CORE:-$(docker ps -q --filter label=com.docker.compose.service=core | head -n 1)}"
log() { echo "==> $(date +%H:%M:%S) $*"; }
untried() { log "the new version is not tried first: $*"; exit 0; }

if [[ "${1:?usage: gate.sh keep, or gate.sh NEW_IMAGE}" == keep ]]; then
  [[ -z "${core}" ]] || docker tag "$(docker inspect -f '{{.Image}}' "${core}")" "${before}"
  exit 0
fi

new="$1"
[[ "${SHADOW:-1}" != 0 ]] || untried "SHADOW=0"
[[ -n "${core}" ]] || untried "no version is running"
id() { docker image inspect -f '{{.Id}}' "$1"; }
[[ "$(id "${new}")" != "$(id "${before}")" ]] || untried "core has not changed"
docker exec "${core}" test -e lib/jwallet/core/tape.rb || untried "the running version is from before the tape"
[[ -n "$(docker exec "${core}" printenv CORE_TOKEN_SHADOW || true)" ]] || untried "the running core has no CORE_TOKEN_SHADOW yet"
room=$(($(sed -n 's/^MemAvailable: *\([0-9]*\) kB/\1/p' /proc/meminfo) / 1024))
[[ ${room} -ge ${SHADOW_ROOM_MB:-5000} ]] || untried "two copies need ${SHADOW_ROOM_MB:-5000} MB of memory, and ${room} are free"

customers=""
# shellcheck disable=SC2329 # the trap calls it
go_home() { [[ -z "${customers}" ]] || docker rm -fv "${customers}" >/dev/null; }
trap go_home EXIT
trap 'exit 130' INT TERM
if [[ "${SHADOW_TRAFFIC:-}" == 1 ]]; then
  log "sending in some made-up customers"
  customers="jwallet-customers-$$"
  settings="$(mktemp)"
  { docker exec "${core}" printenv | grep '^CORE_TOKEN_'; echo "CORE=127.0.0.1:50051"; } >"${settings}"
  # In core's own network, so that it needs no name and no port. Their sales settle as slowly as anybody's.
  docker run -d --name "${customers}" --network "container:${core}" --cpu-shares 256 --env-file "${settings}" \
    -e PER_SECOND="${SHADOW_PER_SECOND:-3}" -e SETTLE_SECONDS=172800 -e SEED="$$" \
    -v "${PWD}/test/shadow/traffic.rb:/traffic.rb:ro" "${before}" ruby /traffic.rb 3600 >/dev/null
  rm -f "${settings}"
  for _ in $(seq 120); do [[ "$(docker logs "${customers}" 2>&1)" == *"are open"* ]] && break; sleep 1; done
fi

log "trying the new version on what the running one is asked"
code=0
LIVE_CORE="${core}" deploy/shadow/try.sh "${new}" "${before}" || code=$?
if [[ ${code} != 0 ]]; then
  echo "The release stops here, and the running version stays. If the differences above are meant, say so in" \
    "deploy/shadow/expected.yml, or release with SHADOW=0." >&2
fi
exit "${code}"
