#!/usr/bin/env bash
# Takes Vault and the logins it gave away while people pay, on a cluster that runs jwallet with components/vault, and
# fails if a request never worked, if a confirmed payment is missing from the ledger, or if more than one request in a
# hundred had to be sent again. About three minutes.
#
#   test/vault/cluster_drill.sh          RATE=10 is the number of requests a second
#
#   until 40 s  logins last 40 seconds instead of an hour, so every service replaces its own several times
#   40 s        Vault is killed, and comes back by itself
#   60 s        every login of core is ended, as after a break-in
#   75 s        core and edge-api are released: new pods get logins of their own
set -euo pipefail
cd "$(dirname "$0")/../.."

jwallet() { kubectl -n jwallet "$@"; }
sql() { jwallet exec -i cockroach-0 -c cockroach -- ./cockroach sql --format=tsv -e "$1" </dev/null | tail -n +2; }
say() { echo "$((SECONDS - begun)) s  $*"; }
users() { sql "SELECT username FROM [SHOW USERS] WHERE username ~ '-[0-9]{10}-'" 2>/dev/null; }
at() { while ((SECONDS - begun < $1)); do sleep 0.5; done; }
services() {
  jwallet get deployment -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.spec.template.spec.volumes[*].name}{"\n"}{end}' |
    awk '/ vault-token/ { print $1 }'
}

report="$(mktemp)"
restore() {
  deploy/k8s/scripts/vault.sh setup >/dev/null
  jwallet delete pod mesh-kill-drill --ignore-not-found --wait=false >/dev/null
  rm -f "${report}"
}
trap restore EXIT

jwallet apply -f test/mesh/payer.yaml >/dev/null
jwallet wait --for=condition=Ready pod/mesh-kill-drill --timeout=60s >/dev/null
VAULT_LOGIN_SECONDS=40 deploy/k8s/scripts/vault.sh setup >/dev/null
# Ends the logins that last an hour, so that everybody asks for a short one.
for service in $(services); do deploy/k8s/scripts/vault.sh cut "${service}" >/dev/null; done
# What is left was made by a Vault that lost its disk, or came back with a backup. It runs out by itself.
nobodys="$(users | awk -F- -v now="$(date +%s)" '$(NF - 1) < now - 60')"
sleep 5

begun=${SECONDS}
began="$(date +%s)"
jwallet exec mesh-kill-drill -- jwallet-loadgen steady --rate "${RATE:-10}" --duration 95 >"${report}" 2>&1 &
load=$!

at 40
say "Vault killed"
jwallet delete pod vault-0 --grace-period=0 --force >/dev/null 2>&1
at 60
deploy/k8s/scripts/vault.sh cut core >/dev/null
say "every login of core ended"
at 75
say "core and edge-api released"
jwallet rollout restart deployment/core deployment/edge-api >/dev/null
for name in core edge-api; do jwallet rollout status "deployment/${name}" --timeout=120s | tail -n 1; done
wait "${load}" || true

echo "logins now: $(users | grep -cvxF "${nobodys:-none}"). A service without work has none until it needs the database again."
old="$(users | grep -vxF "${nobodys:-none}" | awk -F- -v before="$((began - 5))" '$(NF - 1) < before')"
head -n 3 "${report}"
if [[ -n "${old}" ]]; then echo "still there after 90 seconds: ${old}" >&2; exit 1; fi
if grep -Eq '^[0-9,]+ requests, (99|100)\.[0-9]+% worked first time .*, 0 never did' "${report}" && grep -q ', 0 are missing' "${report}"; then
  echo "customers did not notice"
else
  cat "${report}"
  echo "customers noticed" >&2
  exit 1
fi
