#!/usr/bin/env bash
# Teaches the cluster the kinds that components/canary uses (Rollout, AnalysisTemplate and so on).
# Once per cluster, before the first release with that component; safe to run again. The program
# itself is part of the component. When the version changes here, change its image there too.
source "$(dirname "$0")/lib.sh"
VERSION=v1.11.0
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT
cat >"${tmp}/sums" <<SUMS
9d88ed03f214df6122befd574d02e9bdbf28a2b066361886525fb94315ac3b08  analysis-run-crd.yaml
95c0378b10aace2f94728d409a3c9b614971866f00f2a79b24e55925b86df0c6  analysis-template-crd.yaml
9754c558c141cfd738f9ced677c28b79f6ae0c4be9b6780e33bd261f0ba80375  cluster-analysis-template-crd.yaml
761056e1a6e3c9255868950b1db8afa66268fa7d42210dbba45b413d6a0643d5  experiment-crd.yaml
4c4f84b29ee91ea5ca8f86b2f019f168f2091821a661b78e3cb3d0dc0f9baf1d  rollout-crd.yaml
SUMS
while read -r _ file; do
  curl -fsSL --retry 3 -o "${tmp}/${file}" "https://raw.githubusercontent.com/argoproj/argo-rollouts/${VERSION}/manifests/crds/${file}"
done <"${tmp}/sums"
(cd "${tmp}" && sha256sum --quiet -c sums)
# Too large for a plain apply, which keeps a copy in an annotation.
"${KUBECTL[@]}" apply --server-side --force-conflicts -f "${tmp}"/analysis-run-crd.yaml -f "${tmp}"/analysis-template-crd.yaml \
  -f "${tmp}"/cluster-analysis-template-crd.yaml -f "${tmp}"/experiment-crd.yaml -f "${tmp}"/rollout-crd.yaml
"${KUBECTL[@]}" wait --for=condition=Established --timeout=60s crd/rollouts.argoproj.io crd/analysistemplates.argoproj.io \
  crd/analysisruns.argoproj.io crd/experiments.argoproj.io
