#!/usr/bin/env bash
# Installs KEDA, which components/autoscale needs. Once per cluster, and again to upgrade: change
# the version and the checksum together. Usage: install-keda.sh
source "$(dirname "$0")/lib.sh"
VERSION=2.21.2
SHA256=92f869dfbc7f028cdde5f976dc6d3851d746783c47c2f8f68d8ff689f97c89e0

tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT
curl -fsSL --retry 3 -o "${tmp}/keda.yaml" \
  "https://github.com/kedacore/keda/releases/download/v${VERSION}/keda-${VERSION}.yaml"
got="$({ sha256sum "${tmp}/keda.yaml" 2>/dev/null || shasum -a 256 "${tmp}/keda.yaml"; } | cut -d' ' -f1)"
[[ "${got}" == "${SHA256}" ]] || { echo "keda-${VERSION}.yaml is not the file we checked" >&2; exit 1; }

# It looks after our namespace alone, and may read no Secret outside its own: no queue of ours needs
# a password. (The release lets it read every Secret in the cluster.)
cat >"${tmp}/kustomization.yaml" <<YAML
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources: [keda.yaml]
patches:
  # In the mesh (components/mesh), or Kafka and the database would refuse it. Without Istio this says nothing.
  - patch: |-
      apiVersion: v1
      kind: Namespace
      metadata: { name: keda, labels: { istio.io/dataplane-mode: ambient } }
  - target: { kind: ClusterRole, name: ^keda-operator$ }
    patch: |-
      - { op: test, path: /rules/0/resources/4, value: secrets }
      - { op: remove, path: /rules/0/resources/4 }
  - target: { kind: Deployment }
    patch: |-
      - { op: replace, path: /spec/template/spec/containers/0/imagePullPolicy, value: IfNotPresent }
      - { op: replace, path: /spec/template/spec/containers/0/resources/requests/cpu, value: 25m }
$(for name in keda-operator keda-metrics-apiserver; do
  cat <<PATCH
  - patch: |-
      apiVersion: apps/v1
      kind: Deployment
      metadata: { name: ${name}, namespace: keda }
      spec:
        template:
          spec:
            containers:
              - name: ${name}
                env:
                  - { name: WATCH_NAMESPACE, value: "${NAMESPACE}" }
                  - { name: KEDA_RESTRICT_SECRET_ACCESS, value: "true" }
PATCH
done)
  # Kafka tells everyone who connects to go on at "kafka", so KEDA must find our services by their
  # short names, as our own pods do.
  - target: { kind: Deployment, name: ^keda-operator$ }
    patch: |-
      - op: add
        path: /spec/template/spec/dnsConfig
        value: { searches: ["${NAMESPACE}.svc.cluster.local"] }
YAML
"${KUBECTL[@]}" kustomize "${tmp}" >"${tmp}/ours.yaml"
# Too big for the annotation that a plain apply keeps.
"${KUBECTL[@]}" apply --server-side --force-conflicts -f "${tmp}/ours.yaml" >/dev/null
for name in keda-operator keda-metrics-apiserver keda-admission; do
  "${KUBECTL[@]}" -n keda rollout status "deployment/${name}" --timeout=300s
done
"${KUBECTL[@]}" wait apiservice v1beta1.external.metrics.k8s.io --for=condition=Available --timeout=120s
