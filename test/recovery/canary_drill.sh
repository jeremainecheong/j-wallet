#!/usr/bin/env bash
# Does a gradual release stop by itself when the new version is bad, and finish when it is good?
# Sends everyday traffic from inside the cluster, releases TAG, and checks who is live afterwards.
#
#   test/recovery/canary_drill.sh OVERLAY TAG stopped|live [REPORT.json]
#
# Needs an overlay with components/canary, a live release that is not TAG, the images jwallet/*:TAG
# on the nodes, and LOADGEN=1 deploy/k8s/scripts/secrets.sh. test/recovery/faults has bad versions:
#   docker build --build-arg FAULT=refuse --build-arg GOOD=jwallet/core:v1 -t jwallet/core:refuse test/recovery/faults
# RATE is requests a second (30). The traffic goes on for DURATION seconds (240 for a version that
# should be stopped, 1500 for one that should go live).
source "$(dirname "$0")/../../deploy/k8s/scripts/lib.sh"
overlay="${1:?overlay}" tag="${2:?tag}" expect="${3:?stopped or live}" report="${4:-}"
release="${K8S_DIR}/scripts/release.sh"
live() { kc get configmap jwallet-live -o jsonpath='{.data.tag}'; }
before="$(live)"
[[ -n "${before}" && "${before}" != "${tag}" ]] || { echo "a release other than ${tag} must be live" >&2; exit 1; }
duration="${DURATION:-$([[ "${expect}" == live ]] && echo 1500 || echo 240)}"
job="canary-drill-$(date +%s)"

kc apply -f - >/dev/null <<YAML
apiVersion: v1
kind: ServiceAccount
metadata: { name: loadgen }
automountServiceAccountToken: false
---
apiVersion: batch/v1
kind: Job
metadata: { name: ${job}, labels: { app.kubernetes.io/name: loadgen } }
spec:
  backoffLimit: 0
  ttlSecondsAfterFinished: 3600
  template:
    metadata: { labels: { app.kubernetes.io/name: loadgen } }
    spec:
      serviceAccountName: loadgen # whom components/mesh/access.yaml knows
      restartPolicy: Never
      enableServiceLinks: false
      containers:
        - name: loadgen
          image: jwallet/python:${before}
          imagePullPolicy: IfNotPresent
          command: [sh, -c, "jwallet-loadgen steady --edge http://edge-api:3001 --target core:50051 --rate ${RATE:-30} --duration ${duration} --threads 200 --json /tmp/r.json >&2; echo; cat /tmp/r.json"]
          env:
            - { name: CORE_TOKEN_LOADGEN, valueFrom: { secretKeyRef: { name: jwallet-loadgen, key: CORE_TOKEN_LOADGEN } } }
            - { name: LOADGEN_DATABASE_URL, value: "postgresql://loadgen@cockroach:26257/jwallet?sslmode=disable" }
            - { name: VAULT_ADDR, value: "http://vault:8200" }
          volumeMounts: [{ name: vault-token, mountPath: /var/run/secrets/vault, readOnly: true }]
      volumes: # who it is, for a login to the database (components/vault)
        - { name: vault-token, projected: { sources: [{ serviceAccountToken: { audience: vault, expirationSeconds: 3600, path: token } }] } }
YAML
# Making buyers, shops and orders takes a while. Wait until the traffic itself flows.
flowing() {
  kc exec statefulset/prometheus -- wget -qO- 'http://localhost:9090/api/v1/query?query=sum(rate(jwallet_http_request_duration_seconds_count{service="edge-api",route="/v1/balance"}[30s]))>0.1' 2>/dev/null | grep -q '"value"'
}
sleep 35 # whatever an earlier drill sent has gone out of sight
for _ in $(seq 60); do flowing && break; sleep 5; done
flowing || { echo "no traffic after 5 minutes" >&2; kc logs "job/${job}" --tail=20 >&2; exit 1; }

began=${SECONDS}
"${release}" deploy "${overlay}" "${tag}" 2>&1 | grep --line-buffered -vE '^(NOTICE|SET|CREATE|INSERT|ALTER)|^$' || true
took=$((SECONDS - began))

wrong=0
want="$([[ "${expect}" == live ]] && echo "${tag}" || echo "${before}")"
if [[ "$(live)" != "${want}" ]]; then echo "WRONG: $(live) is live, not ${want}"; wrong=1; fi
while read -r service phase image; do
  if [[ "${phase}" != Healthy || "${image}" != *":${want}" ]]; then echo "WRONG: ${service} is ${phase} on ${image}"; wrong=1; fi
done < <(kc get rollouts -o jsonpath='{range .items[*]}{.metadata.name} {.status.phase} {.spec.template.spec.containers[0].image}{"\n"}{end}')

echo "waiting for the traffic to end"
kc wait --for=condition=complete "job/${job}" --timeout="$((duration + 300))s" >/dev/null || { kc logs "job/${job}" --tail=30; wrong=1; }
kc logs "job/${job}" -c loadgen | python3 -c '
import json, sys
text = sys.stdin.read()
data = json.loads(text[text.rindex("\n{") + 1 :])
print("requests %(requests)s, first try failed %(failed_first_try)s, never answered %(never_answered)s, confirmed money moves %(confirmed_money_moves)s, lost %(lost_money_moves)s" % data)
print("problems:", data["problems"] or "none")
if len(sys.argv) > 1: json.dump(data, open(sys.argv[1], "w"), indent=1)
' ${report:+"${report}"} || wrong=1
echo "release.sh took ${took} s; $([[ "${wrong}" == 0 ]] && echo "as it should be: ${want} is live" || echo FAILED)"
exit "${wrong}"
