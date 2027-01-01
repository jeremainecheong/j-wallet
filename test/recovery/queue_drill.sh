#!/usr/bin/env bash
# A rush of sales on a Kubernetes cluster whose workers follow their queues: are workers added in
# time, does every shop hear of every sale, and do the workers go away again? The same rush runs
# first with one worker of each kind, to compare.
#
#   test/recovery/queue_drill.sh compare   one worker of each, then as many as the queues ask for (6 min)
#   test/recovery/queue_drill.sh kill      a rush in which KEDA and a sender are killed (4 min)
#   test/recovery/queue_drill.sh hang      one shop's server hangs: does it bring in every worker? (2 min)
#
# For a test cluster with components/autoscale: it lets webhooks go to addresses inside the cluster
# while it runs. SELL is how many sales a second (500), FOR how many seconds (40).
set -euo pipefail
cd "$(dirname "$0")/../.."
source deploy/k8s/scripts/lib.sh
SELL="${SELL:-500}" FOR="${FOR:-40}"
WORKERS=(webhook-dispatcher webhook-delivery mail-consumer)

# sales ARGUMENTS of sales.rb. In core's pod: with components/vault only core may make shops, and it has the key for their secrets.
sales() {
  local core; core="$(kc get pod -l app.kubernetes.io/name=core --field-selector=status.phase=Running -o name | head -n 1)"
  kc exec -i "${core}" -- env WEBHOOK_ALLOW_HTTP=1 WEBHOOK_ALLOW_PRIVATE_HOSTS=1 bundle exec ruby - "$@" <test/recovery/queues/sales.rb 2> >(grep -v '^Found' >&2)
}
shop() { kc exec drill-shop -- ruby -rnet/http -e 'puts Net::HTTP.get("localhost", ARGV[0], 8080)' "/$1"; }
field() { sed -n "s/.*\"$1\":\([0-9.]*\).*/\1/p"; }
running() { kc get deploy "$1" -o jsonpath='{.status.readyReplicas}'; }
asked() { kc get deploy "$1" -o jsonpath='{.spec.replicas}'; }

prepare() {
  kc create configmap queue-drill --from-file=test/recovery/queues --dry-run=client -o yaml | kc apply -f - >/dev/null
  local image; image="$(kc get deploy webhook-delivery -o jsonpath='{.spec.template.spec.containers[0].image}')"
  kc apply -f - >/dev/null <<Y
apiVersion: v1
kind: Pod
metadata: { name: drill-shop, labels: { app: drill-shop } }
spec:
  terminationGracePeriodSeconds: 0
  containers:
    - name: shop
      image: ${image}
      imagePullPolicy: IfNotPresent
      command: [ruby, /drill/shop.rb]
      readinessProbe: { tcpSocket: { port: 8080 }, periodSeconds: 1 }
      volumeMounts: [{ name: drill, mountPath: /drill }]
  volumes: [{ name: drill, configMap: { name: queue-drill } }]
---
apiVersion: v1
kind: Service
metadata: { name: drill-shop }
spec: { selector: { app: drill-shop }, ports: [{ port: 8080 }] }
Y
  # In the mesh nobody may call a service that names no callers.
  if kc get authorizationpolicy nobody-by-default >/dev/null 2>&1; then
    kc apply -f - >/dev/null <<Y
apiVersion: security.istio.io/v1
kind: AuthorizationPolicy
metadata: { name: drill-shop }
spec:
  selector: { matchLabels: { app: drill-shop } }
  rules: [{ from: [{ source: { principals: ["cluster.local/ns/${NAMESPACE}/sa/webhook-delivery"] } }] }]
Y
  fi
  share_processes true
  kc set env deploy/webhook-delivery WEBHOOK_ALLOW_HTTP=1 WEBHOOK_ALLOW_PRIVATE_HOSTS=1 >/dev/null
  kc rollout status deploy/webhook-delivery --timeout=300s >/dev/null
  kc wait pod/drill-shop --for=condition=Ready --timeout=60s >/dev/null
  sales open 41 http://drill-shop:8080
}
# So that a sender can be killed from inside its pod: nothing in a container can kill its first process.
share_processes() {
  kc patch deploy/webhook-delivery -p "{\"spec\":{\"template\":{\"spec\":{\"shareProcessNamespace\":$1}}}}" >/dev/null
}
tidy() {
  hold ""
  sales close || true
  share_processes null
  kc set env deploy/webhook-delivery WEBHOOK_ALLOW_HTTP- WEBHOOK_ALLOW_PRIVATE_HOSTS- >/dev/null
  kc delete authorizationpolicy/drill-shop >/dev/null 2>&1 || true
  kc delete pod/drill-shop service/drill-shop configmap/queue-drill --ignore-not-found --wait=false >/dev/null
}
# Keeps every kind at this many workers, whatever waits. Empty: they follow their queues.
hold() {
  local note=autoscaling.keda.sh/paused-replicas
  if [[ -n "$1" ]]; then note="${note}=$1"; else note="${note}-"; fi
  kc annotate scaledobject "${WORKERS[@]}" --overwrite "${note}" >/dev/null
}
settled() { # waits until there is one of each again
  local w
  for w in "${WORKERS[@]}"; do
    for _ in $(seq 100); do [[ "$(asked "${w}")" == 1 ]] && break; sleep 5; done
    [[ "$(asked "${w}")" == 1 ]] || { echo "${w} still has $(asked "${w}") workers" >&2; return 1; }
  done
}

# rush NAME [COMMAND to run 20 seconds in]
rush() {
  local name="$1" sold got=0 started peak=0 n file
  shop forget >/dev/null
  file="$(mktemp)"
  started="${SECONDS}"
  sales sell "${FOR}" "${SELL}" >"${file}" &
  local seller=$!
  if [[ -n "${2:-}" ]]; then { sleep 20; "$2"; } & fi
  sleep 3
  sold="$(cat "${file}")"
  echo "== ${name}: ${sold} sales in ${FOR} s"
  while ((got < sold && SECONDS - started < ${LONGEST:-300})); do
    sleep 5
    got="$(shop report | field events)"
    n=(); for w in "${WORKERS[@]}"; do n+=("$(running "${w}")"); done
    ((n[1] > peak)) && peak="${n[1]}"
    printf '  %3d s  %6d arrived, workers: %s read, %s send, %s email\n' $((SECONDS - started)) "${got}" "${n[@]}"
  done
  wait "${seller}"
  # Whatever was sent twice comes when its lease ends, a minute later at most.
  if [[ -n "${2:-}" ]]; then sleep 65; fi
  local result; result="$(shop report)"
  echo "  ${result}, most senders ${peak}"
  if [[ -n "${2:-}" && "$(field twice <<<"${result}")" == 0 ]]; then
    echo "nothing was sent twice, so the sender that was killed held nothing: no proof of anything" >&2
    return 1
  fi
  ((got == sold)) || { echo "LOST: $((sold - got)) of ${sold} never arrived" >&2; return 1; }
}

kill_some() {
  echo "  killing KEDA, and a sender in the middle of its work"
  "${KUBECTL[@]}" -n keda delete pod -l app=keda-operator --grace-period=0 --force >/dev/null 2>&1
  # Deleting the pod, even with --force, asks the sender to stop and gives it 2 seconds, and then it finishes what it
  # holds. A crash does not ask. The oldest, because one that has only just started holds nothing yet.
  kc exec "$(kc get pod -l app.kubernetes.io/name=webhook-delivery --sort-by=.metadata.creationTimestamp -o name | head -n 1)" -- ruby -e '
    sender = Dir["/proc/[0-9]*/cmdline"].find { !it.include?("/#{$$}/") && File.read(it).include?("bin/deliver") }
    Process.kill(:KILL, sender[/\d+/].to_i)'
}

case "${1:-}" in
  compare | kill | hang) trap tidy EXIT; prepare ;;
esac
case "${1:-}" in
  compare)
    hold 1; settled
    rush "one worker of each"
    hold ""; sleep 20
    rush "workers that follow their queues"
    began="${SECONDS}"; settled
    echo "  one of each again $((SECONDS - began)) s after the last webhook"
    ;;
  kill)
    rush "KEDA and a sender killed" kill_some
    ;;
  hang)
    settled
    echo "== a shop whose server never answers: 4000 sales in 20 s"
    sales sell 20 200 hanging >/dev/null
    most=0
    for _ in $(seq 20); do now="$(asked webhook-delivery)"; ((now > most)) && most="${now}"; sleep 3; done
    echo "  most senders ${most}"
    ((most <= 2)) || { echo "one shop brought in ${most} senders" >&2; exit 1; }
    ;;
  *) sed -n '2,/^set/p' "$0" | sed -e '/^set/d' -e 's/^# \{0,1\}//'; exit 1 ;;
esac
