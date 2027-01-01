#!/usr/bin/env bash
# Everything at once, on a cluster that runs overlays/k3s-everything: customers pay and send money, shops refund and
# read their reports, and meanwhile every part is killed in turn, the database too. Then everybody who keeps a copy of
# the books is asked what is in it, and they all have to say the same, to the cent. About 15 minutes.
#
#   test/recovery/everything_drill.sh          break everything, then judge
#   test/recovery/everything_drill.sh judge    only judge, as things are now
#
# Needs LOADGEN=1 deploy/k8s/scripts/secrets.sh. RATE is requests a second (15), GAP the seconds between two parts (25).
source "$(dirname "$0")/../../deploy/k8s/scripts/lib.sh"
RATE="${RATE:-15}" GAP="${GAP:-25}"
wrong=0
sql() { kc exec -i cockroach-0 -c cockroach -- ./cockroach sql -d jwallet --format=tsv -e "$1" </dev/null | tail -n +2; }
right() { echo "  right  $*"; }
wrong() { echo "  WRONG  $*"; wrong=1; }
is() { if [[ "$2" == "$3" ]]; then right "$1: $2"; else wrong "$1: $2, not $3"; fi; } # what, found, wanted
running() { local image; image="$(kc get deployment lake -o jsonpath='{.spec.template.spec.containers[0].image}')"; echo "${image##*:}"; }

# The names of the pods to kill at once, by their label app.kubernetes.io/name. The kernel ends them: nobody is asked.
PARTS=(
  "core" "edge-api" "redis" "kafka" "clickhouse core-ledger-log" "schema-registry recon" "lake-storage lake"
  "fraud-watch core-fraud-findings" "temporal orchestrator" "temporal-postgres" "vault"
  "prometheus alloy tempo pyroscope loki" "waypoint" "ztunnel" "keda argo-rollouts" "webhook-dispatcher webhook-delivery mail-consumer"
  "cockroach" "core's logins" "changefeeds"
)
kill_part() {
  local name
  case "$1" in
    "core's logins") "${K8S_DIR}/scripts/vault.sh" cut core >/dev/null; return ;;
    changefeeds) sql "CANCEL JOBS (SELECT job_id FROM [SHOW CHANGEFEED JOBS] WHERE sink_uri = 'external://journals_topic' AND status = 'running')" >/dev/null; return ;;
  esac
  for name in $1; do
    case "${name}" in
      ztunnel) "${KUBECTL[@]}" -n istio-system delete pod -l app=ztunnel --grace-period=0 --force ;;
      keda) "${KUBECTL[@]}" -n keda delete pod --all --grace-period=0 --force ;;
      # One of its two copies.
      waypoint) kc delete "$(kc get pod -l gateway.networking.k8s.io/gateway-name=waypoint -o name | head -n 1)" --grace-period=0 --force ;;
      *) kc delete pod -l "app.kubernetes.io/name=${name}" --grace-period=0 --force ;;
    esac >/dev/null 2>&1
  done
}

break_everything() {
  local duration=$((GAP * (${#PARTS[@]} + 2))) began part payers reporters
  kc delete pod mesh-kill-drill reports-judge --ignore-not-found --grace-period=0 >/dev/null 2>&1 # of a run that was cut off
  sed "s#jwallet/python:dev#jwallet/python:$(running)#" "${REPO_ROOT}/test/mesh/payer.yaml" | kc apply -f - >/dev/null
  # Like the feed's pod, which may read ClickHouse and write to the database, but one that nobody kills.
  # It makes shops, so it gets core's key for people's names.
  kc get deployment core-reports-feed -o json | python3 -c '
import json, sys
pod = json.load(sys.stdin)["spec"]["template"]
box = pod["spec"]["containers"][0]
for name in ("readinessProbe", "livenessProbe", "startupProbe", "ports", "args"): box.pop(name, None)
box["command"], box["resources"] = ["sleep", "infinity"], {"limits": {"memory": "768Mi"}}
key = {"secretKeyRef": {"name": "jwallet-core", "key": "JWALLET_FIELD_KEYS"}}
box["env"] = [*box.get("env", []), {"name": "JWALLET_FIELD_KEYS", "valueFrom": key}]
pod["spec"].update(restartPolicy="Never", terminationGracePeriodSeconds=0)
print(json.dumps({"apiVersion": "v1", "kind": "Pod", "metadata": {"name": "reports-judge"}, "spec": pod["spec"]}))' | kc apply -f - >/dev/null
  trap 'kc delete pod mesh-kill-drill reports-judge --ignore-not-found --wait=false >/dev/null' EXIT
  kc wait --for=condition=Ready pod/mesh-kill-drill pod/reports-judge --timeout=60s >/dev/null
  # Both run inside the cluster and write to a file there, so that they do not depend on this connection.
  kc exec mesh-kill-drill -- sh -c "jwallet-loadgen steady --rate ${RATE} --duration ${duration} --threads 200 --json /tmp/r.json >/tmp/r.txt 2>&1; echo \$? >/tmp/r.code" &
  payers=$!
  kc exec -i reports-judge -- env PATIENCE=120 bundle exec ruby -Ilib - "${duration}" <"${REPO_ROOT}/test/reports/judge.rb" >"${out}/reports.txt" 2>&1 &
  reporters=$!
  sleep 40 # both make their customers and shops first
  began=${SECONDS}
  for part in "${PARTS[@]}"; do
    echo "$((SECONDS - began)) s  ${part}"
    kill_part "${part}" || echo "could not kill ${part}" >&2
    sleep "${GAP}"
  done
  echo "waiting for the last customers"
  wait "${payers}" || true
  echo "== customers"
  kc exec mesh-kill-drill -- cat /tmp/r.txt | head -n 30
  is "payers, exit code" "$(kc exec mesh-kill-drill -- cat /tmp/r.code)" 0
  echo "== shops"
  if wait "${reporters}"; then right "$(cat "${out}/reports.txt")"; else wrong "$(cat "${out}/reports.txt")"; fi
}

everybody_up() {
  local left
  for _ in $(seq 60); do
    left="$(for in in "${NAMESPACE}" istio-system keda; do "${KUBECTL[@]}" -n "${in}" get pods --no-headers 2>/dev/null; done |
      awk '$3 != "Completed" { split($2, ready, "/"); if (ready[1] != ready[2]) print $1 }')"
    [[ -z "${left}" ]] && break
    sleep 5
  done
  is "pods that did not come back" "${left:-none}" none
}

judge() {
  local id behind
  echo "== the books"
  everybody_up
  is "changefeeds that run" "$(sql "SELECT count(*) FILTER (WHERE status = 'running') = count(*) FILTER (WHERE status != 'canceled') FROM [SHOW CHANGEFEED JOBS]")" t
  is "ledger lines add up to" "$(sql "SELECT COALESCE(sum(amount), 0) FROM ledger.postings")" 0
  is "journals that do not balance" "$(sql "SELECT count(*) FROM (SELECT journal_id FROM ledger.postings GROUP BY journal_id, currency HAVING sum(amount) != 0)")" 0
  is "balances that are not the sum of their lines" "$(sql "
    SELECT count(*) FROM (SELECT ledger_account_id, sum(amount) AS held FROM (SELECT ledger_account_id, amount FROM ledger.balances
      UNION ALL SELECT ledger_account_id, amount FROM ledger.balance_shards) GROUP BY 1) AS b
    FULL JOIN (SELECT ledger_account_id, sum(amount) AS posted FROM ledger.postings GROUP BY 1) AS p USING (ledger_account_id)
    WHERE COALESCE(held, 0) != COALESCE(posted, 0)")" 0
  is "money on its way that nothing explains" "$(sql "SELECT COALESCE(sum(unexplained), 0) FROM monitoring.clearing")" 0
  is "payments whose end is not known" "$(sql "SELECT count(*) FROM integration.idempotency_requests WHERE status = 'IN_PROGRESS' AND created_at < now() - INTERVAL '2 minutes'")" 0

  # The sealed log has to reach the last journal first.
  for _ in $(seq 60); do
    behind="$(sql "SELECT (SELECT count(*) FROM ledger.journals) - (SELECT COALESCE(max(size), 0) FROM monitoring.ledger_log)")"
    [[ "${behind}" == 0 ]] && break
    sleep 3
  done
  is "journals that are not sealed" "${behind}" 0
  id="everything-drill-$(date +%s)"
  sql "INSERT INTO recon.runs (run_type, idempotency_key) VALUES ('ledger_integrity', '${id}-i'), ('ledger_log', '${id}-l')" >/dev/null
  for _ in $(seq 60); do
    [[ "$(sql "SELECT count(*) FROM recon.runs WHERE idempotency_key LIKE '${id}%' AND status IN ('DONE', 'FAILED')")" == 2 ]] && break
    sleep 3
  done
  is "recon's own checks that finished" "$(sql "SELECT count(*) FROM recon.runs WHERE idempotency_key LIKE '${id}%' AND status = 'DONE'")" 2
  is "what they found" "$(sql "SELECT count(*) FROM recon.exceptions WHERE kind = 'drift' AND resolved_at IS NULL")" 0

  # The lake: every row against the database. A load brings in the last of them.
  kc rollout status deployment/lake --timeout=120s >/dev/null
  for _ in $(seq 120); do
    [[ "$(sql "SELECT max(cut) / 1e9 > (SELECT extract(epoch FROM max(created_at))::DECIMAL FROM ledger.journals) FROM lake.cuts")" == t ]] && break
    sleep 5
  done
  if kc exec deployment/lake -- jwallet-lake check 2>/dev/null | tail -n 1 >"${out}/lake.txt"; then right "the lake: $(cat "${out}/lake.txt")"; else wrong "the lake: $(cat "${out}/lake.txt")"; fi
  is "Flink's jobs that run" "$(kc exec deployment/fraud-watch -c job-manager -- curl -fsS http://localhost:8081/jobs/overview | grep -o '"state":"RUNNING"' | wc -l)" 1
}

out="$(mktemp -d)"
[[ "${1:-}" == judge ]] || break_everything
judge
exit "${wrong}"
