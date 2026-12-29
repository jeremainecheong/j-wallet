#!/usr/bin/env bash
# Lose the database under load and bring it back from its backups, on a new
# server. The live database is only read. Needs the stack (test/README.md).
#
#   test/recovery/restore_drill.sh [SECONDS_BETWEEN_BACKUPS]     default 10
#
# Backs up the way deploy/k8s/scripts/backup.sh does (a full copy, then the
# changes, with history), while payments run. Then restores into an empty
# CockroachDB and compares every journal, posting and balance with what the live
# database held at the moment of the last backup. Prints how long it took and how
# much was lost. Fails if anything from before that moment is missing or differs.
set -euo pipefail
cd "$(dirname "$0")/../.."

gap="${1:-10}"
live="${COCKROACH_CONTAINER:-$(docker ps -q --filter label=com.docker.compose.service=cockroach | head -n 1)}"
[[ -n "${live}" ]] || { echo "no running cockroach container; set COCKROACH_CONTAINER" >&2; exit 1; }
name="jwallet-restore-drill-$$"
uri="nodelocal://1/${name}"
work="$(mktemp -d)"
load=
trap '[[ -z "${load}" ]] || kill "${load}" 2>/dev/null || true
      docker rm -fv "${name}" >/dev/null 2>&1 || true
      docker exec "${live}" rm -rf "/cockroach/cockroach-data/extern/${name}" || true
      rm -rf "${work}"' EXIT

sql() { docker exec "$1" ./cockroach sql --insecure -d jwallet --format=tsv -e "$2"; }
scalar() { sql "$1" "$2" | tail -n 1; }
say() { printf '%-46s %s\n' "$1" "$2"; }

# A number that changes if any row, amount or balance does.
books() { # container, optional time
  local as_of="${2:+AS OF SYSTEM TIME '$2'}"
  scalar "$1" "SELECT concat_ws(' ',
      (SELECT count(*) FROM ledger.journals),
      (SELECT xor_agg(fnv64(id::STRING, kind)) FROM ledger.journals),
      (SELECT xor_agg(fnv64(journal_id::STRING, ledger_account_id::STRING, amount::STRING, currency)) FROM ledger.postings),
      (SELECT xor_agg(fnv64(ledger_account_id::STRING, amount::STRING)) FROM
        (SELECT ledger_account_id, sum(amount) AS amount FROM ledger.account_totals GROUP BY 1)))
    FROM (VALUES (1)) AS one ${as_of};"
}

(cd python && uv run jwallet-loadgen steady --rate 30 --duration "$((gap * 2 + 40))" >"${work}/load.md" 2>&1) &
load=$!
sleep 10
sql "${live}" "BACKUP INTO '${uri}' WITH revision_history;" >/dev/null
sleep "${gap}"
sql "${live}" "BACKUP INTO LATEST IN '${uri}' WITH revision_history;" >/dev/null
saved="$(scalar "${live}" "SELECT max(end_time)::STRING FROM [SHOW BACKUP FROM LATEST IN '${uri}'];")"
sleep "${gap}"

# The moment the live server is taken as lost.
lost_at="$(scalar "${live}" "SELECT now()::STRING;")"
expected="$(books "${live}" "${saved}")"
lost="$(scalar "${live}" "SELECT count(*) FROM ledger.journals WHERE created_at > '${saved}' AND created_at <= '${lost_at}';")"
docker cp -q "${live}:/cockroach/cockroach-data/extern/${name}" "${work}/backup"

started=${SECONDS}
image="$(docker inspect -f '{{.Config.Image}}' "${live}")"
docker run -d --name "${name}" "${image}" start-single-node --insecure >/dev/null
until docker exec "${name}" ./cockroach sql --insecure -e "SELECT 1;" >/dev/null 2>&1; do sleep 0.5; done
docker exec "${name}" mkdir -p /cockroach/cockroach-data/extern
docker cp -q "${work}/backup" "${name}:/cockroach/cockroach-data/extern/${name}"
docker exec "${name}" ./cockroach sql --insecure -e "RESTORE FROM LATEST IN '${uri}';" >/dev/null
restored=$((SECONDS - started))
found="$(books "${name}")"
wait "${load}" || { cat "${work}/load.md"; exit 1; }

say "backup size" "$(du -sh "${work}/backup" | cut -f1)"
say "journals restored" "${found%% *}"
say "empty server to restored database" "${restored} s"
say "restored up to" "${saved}"
say "server lost at" "${lost_at}"
say "journals made in between, lost" "${lost}"
if [[ "${found}" == "${expected}" ]]; then
  say "everything before the last backup" "there, to the cent"
else
  say "everything before the last backup" "DIFFERS: expected ${expected}, found ${found}"
  exit 1
fi
