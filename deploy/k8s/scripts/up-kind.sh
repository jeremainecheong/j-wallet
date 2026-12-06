#!/usr/bin/env bash
# One command to a local cluster: creates the kind cluster if needed, builds
# and loads the images, sets the Stripe secret and brings everything up.
# Usage: up-kind.sh [ENV_FILE]
#   OVERLAY=kind-fake  use the offline Stripe fake instead of the sandbox
source "$(dirname "$0")/lib.sh"
cluster=jwallet
if ! kind get clusters | grep -qx "${cluster}"; then
  kind create cluster --config "${K8S_DIR}/kind-cluster.yaml"
fi
export KUBE_CONTEXT="kind-${cluster}"
KUBECTL=(kubectl --context "${KUBE_CONTEXT}")

list="$(mktemp)"
"$(dirname "$0")/build-images.sh" > "${list}"   # stops here if a build fails
mapfile -t images < "${list}"; rm -f "${list}"
kind load docker-image --name "${cluster}" "${images[@]}"

"$(dirname "$0")/secrets.sh" "${1:-}"
"$(dirname "$0")/up.sh" "${OVERLAY:-kind}"
