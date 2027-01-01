#!/usr/bin/env bash
# One command to a local cluster: creates the kind cluster if needed, builds
# and loads the images, sets the secrets and brings everything up.
# Usage: up-kind.sh [ENV_FILE]
#   Uses the offline Stripe fake. OVERLAY=kind-sandbox uses the Stripe sandbox
#   with the sk_test_ keys from ENV_FILE instead.
source "$(dirname "$0")/lib.sh"
cluster=jwallet
if ! kind get clusters | grep -qx "${cluster}"; then
  kind create cluster --config "${K8S_DIR}/kind-cluster.yaml"
fi
export KUBE_CONTEXT="kind-${cluster}"
KUBECTL=(kubectl --context "${KUBE_CONTEXT}")

list="$(mktemp)"
"$(dirname "$0")/build-images.sh" > "${list}"   # stops here if a build fails
if [[ "${OVERLAY:-}" == *fraud-watch* ]]; then "$(dirname "$0")/build-images.sh" fraud-watch >> "${list}"; fi
if [[ "${OVERLAY:-}" == *lake* ]]; then "$(dirname "$0")/build-images.sh" lake >> "${list}"; fi
mapfile -t images < "${list}"; rm -f "${list}"
kind load docker-image --name "${cluster}" "${images[@]}"

LOADGEN=1 "$(dirname "$0")/secrets.sh" "${1:-}"
"$(dirname "$0")/up.sh" "${OVERLAY:-kind}"
