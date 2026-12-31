#!/usr/bin/env bash
# Installs or upgrades Istio (components/mesh/istio.yaml). Safe to run any number of times; up.sh and
# release.sh run it when the overlay uses the mesh.
#   mesh.sh install [istioctl options]   default; the options also come from MESH_OPTIONS
#   mesh.sh uninstall  removes Istio and its settings; run it after the namespace is gone
# Downloads istioctl to ~/.cache/jwallet, checked against the sums below. Set ISTIOCTL to use your own.
source "$(dirname "$0")/lib.sh"
ISTIO=1.32.2
GATEWAY_API=v1.7.0 # the version Istio 1.32 is built with

sum_of() {
  case "$1" in
    linux-amd64) echo c227513cc33f90c84c303d50642eee987c3a9081a1a07ed8a989625503abc9e1 ;;
    linux-arm64) echo 6c264cd9f87c89d41caedaa42b36159ceebe7d41d8110ff140779311042258db ;;
    osx-amd64) echo f6fc2512ca1484c51ba559753b9269335b61751abdbba09a90c0173492c58ebc ;;
    osx-arm64) echo 018e79f7fa9292a3e1e7b35e9234106e852ea1f7b461a41e0b584dad41c4cd3a ;;
    gateway-api) echo 4e2602c4cbe1afbc394d86f4ac6522e1a5263b01133bba1e40a6d1a549e753a1 ;;
    *) echo "no istioctl for $1" >&2; return 1 ;;
  esac
}
# fetch URL SUM FILE
fetch() {
  curl -sSfL --retry 3 -o "$3.part" "$1"
  local got
  got="$({ sha256sum "$3.part" 2>/dev/null || shasum -a 256 "$3.part"; } | cut -d' ' -f1)"
  [[ "${got}" == "$2" ]] || { echo "$1 is not the file we expect" >&2; rm -f "$3.part"; return 1; }
  mv "$3.part" "$3"
}

cache="${XDG_CACHE_HOME:-${HOME}/.cache}/jwallet"
mkdir -p "${cache}"
istioctl="${ISTIOCTL:-${cache}/istioctl-${ISTIO}}"
if [[ ! -x "${istioctl}" ]]; then
  os="$(uname -s)"; [[ "${os}" == Darwin ]] && os=osx || os=linux
  arch="$(uname -m)"; [[ "${arch}" == x86_64 ]] && arch=amd64 || arch=arm64
  sum="$(sum_of "${os}-${arch}")"
  fetch "https://github.com/istio/istio/releases/download/${ISTIO}/istioctl-${ISTIO}-${os}-${arch}.tar.gz" "${sum}" "${cache}/istioctl.tar.gz"
  tar xzf "${cache}/istioctl.tar.gz" -C "${cache}" istioctl
  mv "${cache}/istioctl" "${istioctl}"
  rm "${cache}/istioctl.tar.gz"
fi
ISTIOCTL_CMD=("${istioctl}" ${KUBE_CONTEXT:+--context "${KUBE_CONTEXT}"})

case "${1:-install}" in
  install)
    # Istio reads these kinds. k3s brings them with Traefik; leave them to it then.
    if ! "${KUBECTL[@]}" get crd httproutes.gateway.networking.k8s.io >/dev/null 2>&1; then
      fetch "https://github.com/kubernetes-sigs/gateway-api/releases/download/${GATEWAY_API}/standard-install.yaml" \
        "$(sum_of gateway-api)" "${cache}/gateway-api.yaml"
      "${KUBECTL[@]}" apply --server-side -f "${cache}/gateway-api.yaml" >/dev/null
    fi
    # Only the node software knows where k3s keeps its network settings.
    platform=""
    "${KUBECTL[@]}" get nodes -o jsonpath='{.items[*].status.nodeInfo.kubeletVersion}' | grep -q k3s && platform=k3s
    # New pods cannot join without istiod, so where there are machines to lose there are two of it.
    copies=1
    (($("${KUBECTL[@]}" get nodes -o name | wc -l) > 1)) && copies=2
    # shellcheck disable=SC2086 # MESH_OPTIONS is a list
    "${ISTIOCTL_CMD[@]}" install -y -f "${K8S_DIR}/components/mesh/istio.yaml" \
      ${platform:+--set "values.global.platform=${platform}"} --set "values.pilot.replicaCount=${copies}" --readiness-timeout 10m ${MESH_OPTIONS:-} "${@:2}"
    ;;
  uninstall)
    "${ISTIOCTL_CMD[@]}" uninstall --purge -y
    "${KUBECTL[@]}" delete namespace istio-system --ignore-not-found
    ;;
  *) sed -n '2,/^source/p' "$0" | sed -e '/^source/d' -e 's/^# \{0,1\}//'; exit 1 ;;
esac
