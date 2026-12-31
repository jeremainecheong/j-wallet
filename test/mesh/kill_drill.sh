#!/usr/bin/env bash
# Breaks the mesh while people pay, on a cluster that runs jwallet with components/mesh, and fails if a request
# never worked, if a confirmed payment is missing from the ledger, or if more than one request in a hundred had to be
# sent again (a proxy that dies takes the connections it holds with it). About two minutes.
#
#   test/mesh/kill_drill.sh          RATE=10 is the number of requests a second
#
#   10 s  ztunnel, which encrypts for the whole machine, is killed on every machine
#   30 s  ztunnel is replaced, as in an upgrade
#   55 s  istiod, which gives out certificates, is taken away
#   60 s  and core, edge-api and web are released without it: the old copies must stay
#   85 s  istiod comes back and the release finishes by itself
set -euo pipefail
cd "$(dirname "$0")/../.."

istio() { kubectl -n istio-system "$@"; }
jwallet() { kubectl -n jwallet "$@"; }
say() { echo "$((SECONDS - begun)) s  $*"; }
at() { while ((SECONDS - begun < $1)); do sleep 0.5; done; }

copies="$(istio get deployment/istiod -o jsonpath='{.spec.replicas}')"
report="$(mktemp)"
trap 'istio scale deployment/istiod --replicas="${copies}" >/dev/null; jwallet delete pod mesh-kill-drill --ignore-not-found --wait=false >/dev/null; rm -f "${report}"' EXIT

jwallet apply -f test/mesh/payer.yaml >/dev/null
jwallet wait --for=condition=Ready pod/mesh-kill-drill --timeout=60s >/dev/null
begun=${SECONDS}
jwallet exec mesh-kill-drill -- jwallet-loadgen steady --rate "${RATE:-10}" --duration 110 >"${report}" 2>&1 &
load=$!

at 10
say "ztunnel killed"
istio delete pod -l app=ztunnel --grace-period=0 --force >/dev/null 2>&1
at 30
say "ztunnel replaced"
istio rollout restart daemonset/ztunnel >/dev/null
at 55
istio scale deployment/istiod --replicas=0 >/dev/null
istio wait --for=delete pod -l app=istiod --timeout=30s >/dev/null
say "istiod gone"
at 60
say "core, edge-api and web released"
jwallet rollout restart deployment/core deployment/edge-api deployment/web >/dev/null
at 85
istio scale deployment/istiod --replicas="${copies}" >/dev/null
say "istiod back"
for name in core edge-api web; do jwallet rollout status "deployment/${name}" --timeout=120s | tail -n 1; done
say "release finished"

wait "${load}" || true
head -n 3 "${report}"
if grep -Eq '^[0-9,]+ requests, (99|100)\.[0-9]+% worked first time .*, 0 never did' "${report}" && grep -q ', 0 are missing' "${report}"; then
  echo "customers did not notice"
else
  cat "${report}"
  echo "customers noticed" >&2
  exit 1
fi
