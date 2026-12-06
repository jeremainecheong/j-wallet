# Shared by the scripts in this folder. Honours KUBECONFIG as kubectl does,
# KUBE_CONTEXT (passed as --context) and JWALLET_NAMESPACE (default jwallet).
set -euo pipefail
K8S_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "${K8S_DIR}/../.." && pwd)"
NAMESPACE="${JWALLET_NAMESPACE:-jwallet}"
KUBECTL=(kubectl ${KUBE_CONTEXT:+--context "${KUBE_CONTEXT}"})
kc() { "${KUBECTL[@]}" -n "${NAMESPACE}" "$@"; }
