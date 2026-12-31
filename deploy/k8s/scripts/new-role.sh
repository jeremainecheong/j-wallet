#!/usr/bin/env bash
# Scaffolds base/apps/<role> for a new service role.
# Usage: new-role.sh <role> <image> [port] [command...]
#   new-role.sh ledger-api jwallet/core:dev 50052 bin/ledger_api
# Then add the role to base/apps/kustomization.yaml, and, if it needs a new
# image, an entry in scripts/build-images.sh.
source "$(dirname "$0")/lib.sh"
role="${1:?role}"; image="${2:?image}"; port="${3:-}"; shift $(( $# < 3 ? $# : 3 ))
dir="${K8S_DIR}/base/apps/${role}"
[[ -e "${dir}" ]] && { echo "${dir} exists" >&2; exit 1; }
mkdir -p "${dir}"
uid=10001; [[ "${image}" == jwallet/web:* ]] && uid=1000
cmd=""; if [[ $# -gt 0 ]]; then cmd="          command: [$(printf '"%s", ' "$@" | sed 's/, $//')]"; fi

cat > "${dir}/deployment.yaml" <<YAML
apiVersion: v1
kind: ServiceAccount
metadata:
  name: ${role}
automountServiceAccountToken: false
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: ${role}
  labels:
    app.kubernetes.io/name: ${role}
spec:
  replicas: 1
  selector:
    matchLabels:
      app.kubernetes.io/name: ${role}
  template:
    metadata:
      labels:
        app.kubernetes.io/name: ${role}
    spec:
      enableServiceLinks: false
      serviceAccountName: ${role}
      securityContext:
        runAsNonRoot: true
        runAsUser: ${uid}
        runAsGroup: ${uid}
      containers:
        - name: ${role}
          image: ${image}
          imagePullPolicy: IfNotPresent
${cmd}
          ports:
            - name: metrics
              containerPort: 9394
          envFrom:
            - configMapRef:
                name: jwallet-config
            # Secrets: add a secretRef to a Secret of its own in secrets.sh, never
            # another role's.
          securityContext:
            allowPrivilegeEscalation: false
            capabilities:
              drop: [ALL]
          resources:
            requests:
              cpu: 50m
              memory: 128Mi
            limits:
              memory: 512Mi
YAML
sed -i '/^$/d' "${dir}/deployment.yaml"
resources="  - deployment.yaml"
if [[ -n "${port}" ]]; then
  # Insert the port after imagePullPolicy and add a Service.
  sed -i "s|^          ports:|&\n            - name: http\n              containerPort: ${port}|" "${dir}/deployment.yaml"
  cat > "${dir}/service.yaml" <<YAML
apiVersion: v1
kind: Service
metadata:
  name: ${role}
  labels:
    app.kubernetes.io/name: ${role}
spec:
  selector:
    app.kubernetes.io/name: ${role}
  ports:
    - name: http
      port: ${port}
      targetPort: http
YAML
  resources+=$'\n  - service.yaml'
fi
cat > "${dir}/kustomization.yaml" <<YAML
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
${resources}
YAML
echo "created ${dir}; add '  - ${role}' to base/apps/kustomization.yaml and add probes if it serves traffic,
and say who it may call and who may call it in components/mesh/access.yaml.
If it uses the database, add it to components/vault too: a line in logins.txt and its name in kustomization.yaml.
scripts/check-mesh.py says what is missing."
