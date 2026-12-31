# Shared by the scripts in this folder. Honours KUBECONFIG as kubectl does,
# KUBE_CONTEXT (passed as --context) and JWALLET_NAMESPACE (default jwallet).
set -euo pipefail
K8S_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "${K8S_DIR}/../.." && pwd)"
NAMESPACE="${JWALLET_NAMESPACE:-jwallet}"
KUBECTL=(kubectl ${KUBE_CONTEXT:+--context "${KUBE_CONTEXT}"})
# Not "create | apply": that would take the mesh label off a namespace that has it, and every pod out of the mesh.
ensure_namespace() { "${KUBECTL[@]}" get namespace "${NAMESPACE}" >/dev/null 2>&1 || "${KUBECTL[@]}" create namespace "${NAMESPACE}" >/dev/null; }
uses_mesh() { grep -q '^    istio.io/dataplane-mode: ambient$' "$1"; } # rendered manifest
uses_vault() { grep -q '^ *secretName: cockroach-certs$' "$1"; } # rendered manifest
kc() { "${KUBECTL[@]}" -n "${NAMESPACE}" "$@"; }

# Fails early when an overlay with components/autoscale (manifest file) goes to a cluster without KEDA.
check_keda() {
  grep -q '^kind: ScaledObject$' "$1" || return 0
  "${KUBECTL[@]}" get crd scaledobjects.keda.sh >/dev/null 2>&1 && return 0
  echo "this overlay adds workers when queues grow; run scripts/install-keda.sh once" >&2
  return 1
}
# The database as it runs now: from before components/vault it asks nobody who they are, and wants to hear --insecure.
database_is_open() { [[ "$(kc get statefulset cockroach --ignore-not-found -o jsonpath='{.spec.template.spec.containers[0].args}')" == *--insecure* ]]; }
database_flags() { if database_is_open; then echo --insecure; fi; }
