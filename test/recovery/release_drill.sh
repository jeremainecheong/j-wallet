#!/usr/bin/env bash
# Does anyone notice a release? Sends everyday traffic to a Kubernetes cluster that runs one
# version, releases another one with its database changes, then puts the first version back.
#
#   test/recovery/release_drill.sh OVERLAY TAG [REPORT.json]
#
# Needs a live release (deploy/k8s/scripts/release.sh deploy) that is not TAG, and the images
# jwallet/*:TAG on the nodes. EDGE, CORE and ADMIN_DATABASE_URL say where to reach the cluster
# (default: the node ports of a kind cluster, and core through a port-forward). The edge
# must allow the traffic of one address: RATE_LIMIT_PER_SECOND and ADDRESS_LIMIT_MULTIPLIER=100000.
set -euo pipefail
cd "$(dirname "$0")/../.."
overlay="${1:?overlay}" tag="${2:?tag}"
release="${PWD}/deploy/k8s/scripts/release.sh"
log="$(mktemp)"
report=()
if [[ -n "${3:-}" ]]; then report=(--json "$(realpath "$3")"); fi

script="$(mktemp)"
cat >"${script}" <<DRILL
step() { echo "\$(date +%T) \$*"; "${release}" "\$@"; echo "\$(date +%T) \$1 ended with \$?"; }
step deploy ${overlay} ${tag}
sleep 15
step rollback
DRILL
trap 'grep -E "^[0-9:]+ [a-z]+ |^applying|^error|not come up" "${log}" || true; rm -f "${script}"; echo "everything release.sh said: ${log}"' EXIT
cd python
uv run jwallet-loadgen steady --edge "${EDGE:-http://127.0.0.1:30301}" --target "${CORE:-127.0.0.1:50051}" \
  --rate "${RATE:-30}" --duration "${DURATION:-300}" --threads 400 "${report[@]}" \
  --event "10:bash ${script} >${log} 2>&1"
