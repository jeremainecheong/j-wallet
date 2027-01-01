#!/usr/bin/env bash
# Builds and starts the shared demo on this server, for the address given. Run as root by `jw-oracle deploy`, and
# safe to run again. Works on any Linux server with Docker and about 8 GB of memory.
#   deploy/oracle/box/release.sh jwallet.duckdns.org
#   BUILD=0 ...   start with the images already here
#   SHADOW=0 ...  without trying the new core first (deploy/shadow/gate.sh)
set -euo pipefail

export SITE_HOST="${1:?usage: release.sh HOST}"
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
KEYS="${KEYS:-/srv/jwallet/keys.env}"
# Set with `jw-oracle fraud-watch on|off`, and kept from one release to the next.
FRAUD_WATCH_OFF="${FRAUD_WATCH_OFF:-/srv/jwallet/fraud-watch.off}"

log() { echo "==> $(date +%H:%M:%S) $*"; }

# Made once. The database cannot be read without the first two.
if [[ ! -s "$KEYS" ]]; then
  key() { openssl rand -hex 32; }
  (
    umask 077
    cat >"$KEYS.new" <<EOF
JWALLET_FIELD_KEYS=box:$(key)
WEBHOOK_SECRET_KEYS=box:$(key)
MAIL_SECRETS_KEY=$(key)
SECRET_KEY_BASE=$(key)$(key)
OPS_API_TOKEN=$(key)
CORE_TOKEN_EDGE_API=$(key)
CORE_TOKEN_ORCHESTRATOR=$(key)
CORE_TOKEN_LOADGEN=$(key)
CORE_TOKEN_SHADOW=$(key)
LEDGER_LOG_KEY=$(key)
CLICKHOUSE_PASSWORD=$(key)
STRIPE_WEBHOOK_SECRET=whsec_$(key)
EOF
    mv "$KEYS.new" "$KEYS"
  )
fi
# Servers older than the ledger log, shadow testing or ClickHouse.
for name in LEDGER_LOG_KEY CORE_TOKEN_SHADOW CLICKHOUSE_PASSWORD; do
  grep -q "^$name=" "$KEYS" || echo "$name=$(openssl rand -hex 32)" >>"$KEYS"
done

# Strangers share this world: see "Public deployment" in ruby/demo/README.md.
export JWALLET_SHARED_DEMO=1 ADDRESS_LIMIT_MULTIPLIER=1
export FRAUD_WATCH_LATE_SECONDS=259200 # see the Makefile
export DEMO_UTC_OFFSET="${DEMO_UTC_OFFSET:-+0800}"
export WEB_BASE_URL="https://$SITE_HOST"
export CHECKOUT_BASE_URL="$WEB_BASE_URL/checkout" PAYMENT_LINK_BASE_URL="$WEB_BASE_URL/pay"

compose=(docker compose --env-file "$KEYS")
parts=("" .apps .demo .public)
[[ -e "$FRAUD_WATCH_OFF" ]] || parts+=(.fraud-watch .public-fraud-watch)
for part in "${parts[@]}"; do compose+=(-f "deploy/compose/docker-compose$part.yml"); done
compose+=(--profile demo)

image_id() { docker image inspect --format '{{.Id}}' jwallet/demo:dev 2>/dev/null || true; }
demo_state() {
  "${compose[@]}" exec -T demo ruby -rnet/http -rjson \
    -e 'puts JSON.parse(Net::HTTP.get(URI("http://127.0.0.1:4020/status"))).values_at("state", "percent").join(" ")' 2>/dev/null || true
}
wait_for_world() {
  local state=""
  for _ in $(seq 1 360); do
    state="$(demo_state)"
    case "$state" in
      ready*) return 0 ;;
      failed*) break ;;
    esac
    sleep 10
  done
  echo "the demo world was not built (last seen: ${state:-no answer})" >&2
  "${compose[@]}" logs --tail 40 demo >&2
  return 1
}

running="$("${compose[@]}" ps --quiet demo 2>/dev/null || true)"
# What the running demo was made from, and not the newest image here: a release that failed may have built that one already.
before=""
[[ -z "$running" ]] || before="$(docker inspect --format '{{.Image}}' "$running")"

if [[ "${BUILD:-1}" != 0 ]]; then
  deploy/shadow/gate.sh keep
  # One at a time: together they need more memory than a small server has.
  services=(stripe-fake core orchestrator stripe-bridge edge-api webhook-dispatcher mail-consumer demo web)
  [[ -e "$FRAUD_WATCH_OFF" ]] || services+=(fraud-watch)
  for service in "${services[@]}"; do
    log "building $service"
    "${compose[@]}" build --quiet "$service"
  done
  # Nothing has changed for anybody yet. Few visit a demo, so some made-up customers come along.
  SHADOW_TRAFFIC=1 deploy/shadow/gate.sh jwallet/core:dev
fi

log "starting the databases and queues"
"${compose[@]}" up -d --wait cockroach clickhouse kafka redis temporal-postgres temporal
db/migrate.sh migrations
db/migrate.sh seeds
db/changefeeds.sh

log "starting jwallet"
others="$("${compose[@]}" config --services | grep -vx demo)"
# shellcheck disable=SC2086 # one name per service
"${compose[@]}" up -d --wait --remove-orphans $others
# Compose does not see that the contents of a file it mounts changed.
"${compose[@]}" restart caddy
"${compose[@]}" exec -T orchestrator bin/schedules
"${compose[@]}" up -d --wait demo

log "building the demo world (ten to twenty minutes on two cores)"
wait_for_world
# A new version keeps the old world, which may lack what the new pages show.
if [[ -n "$running" && "$before" != "$(image_id)" ]]; then
  "${compose[@]}" exec -T demo bin/start-over
  sleep 5
  wait_for_world
fi

docker image prune --force >/dev/null
docker builder prune --force --keep-storage 10GB >/dev/null
log "jwallet is running at $WEB_BASE_URL"
