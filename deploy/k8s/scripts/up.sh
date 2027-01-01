#!/usr/bin/env bash
# Applies an overlay and brings the stack up in order: data stores, then
# migrations, then the service roles, then Temporal schedules.
# Usage: up.sh <overlay>  (kind, kind-sandbox, k3s, k3s-aws)
# The Secrets must exist first (scripts/secrets.sh).
source "$(dirname "$0")/lib.sh"
overlay="${1:?usage: up.sh <overlay>}"

rendered="$(mktemp)"
trap 'rm -f "${rendered}"' EXIT
"${KUBECTL[@]}" kustomize "${K8S_DIR}/overlays/${overlay}" >"${rendered}"
check_keda "${rendered}"
if grep -qx 'kind: Rollout' "${rendered}"; then
  echo "${overlay} releases gradually; use: release.sh deploy ${overlay} <tag>" >&2
  exit 1
fi
# Before the first pod, which would otherwise start outside the mesh.
if uses_mesh "${rendered}"; then "$(dirname "$0")/mesh.sh" install; fi
"${KUBECTL[@]}" apply -f "${rendered}"

echo "waiting for data stores"
for sts in cockroach kafka temporal-postgres; do kc rollout status "statefulset/${sts}" --timeout=600s; done
kc wait deployment -l jwallet.dev/tier=infra --for=condition=Available --timeout=600s

"$(dirname "$0")/migrate.sh"

if uses_vault "${rendered}"; then
  "$(dirname "$0")/vault.sh" setup
  "$(dirname "$0")/vault.sh" doors shut
fi

# Services that started before the schema existed may be in crash back-off.
echo "restarting service roles"
kc rollout restart deployment -l jwallet.dev/tier=app
for d in $(kc get deployment -l jwallet.dev/tier=app -o name); do
  kc rollout status "${d}" --timeout=300s
done
# Temporal schedules (ledger integrity, payouts); safe to re-run.
if kc get deployment orchestrator >/dev/null 2>&1; then
  kc exec deployment/orchestrator -- bin/schedules
fi
kc get pods -o wide
