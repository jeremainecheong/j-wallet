#!/usr/bin/env bash
# Starts (or restarts) J-Wallet's Ruby processes for the stress and break-it
# tests, natively, one log each under $STRESS_LOG_DIR (default /tmp/stress).
# Needs CockroachDB, Kafka, Redis and Temporal up (make up migrate seed
# changefeeds), Ruby gems installed per app, and the Stripe fake on :12111.
#
#   test/stress/stack.sh             # every service
#   test/stress/stack.sh core edge   # just these (the chaos tests restart one at a time)
#   test/stress/stack.sh --kill core # SIGKILL one service
#   test/stress/stack.sh --signal STOP core   # any signal, to the whole service (jwallet-loadgen torture freezes core)
#   test/stress/stack.sh core core-2 edge edge-2   # second copies, never started by default (test/recovery/copies_drill.sh)
#   test/stress/stack.sh --run COMMAND   # something in ruby/core with the same settings
#   test/stress/stack.sh fraud-findings   # what Flink finds, when python/fraud_watch runs too; never started by default
#   test/stress/stack.sh --keys      # create two merchants, write their keys to $STRESS_LOG_DIR/env
#
# Services: core settlements ledger-log reports-feed orchestrator bridge-web bridge-worker bridge-sweeper edge dispatcher delivery mail-consumer mail-sender
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
logs="${STRESS_LOG_DIR:-/tmp/stress}"
mkdir -p "$logs"

export DATABASE_URL="${DATABASE_URL:-postgresql://ruby_core@localhost:26257/jwallet?sslmode=disable}"
export JWALLET_FIELD_KEYS="${JWALLET_FIELD_KEYS:-local:6c6f63616c2d6f6e6c792d6e6f742d612d7365637265742d6b65792d30303031}"
export WEBHOOK_SECRET_KEYS="${WEBHOOK_SECRET_KEYS:-local:6c6f63616c2d776562686f6f6b2d6b6579732d6e6f742d612d73656372657431}"
export LEDGER_LOG_KEY="${LEDGER_LOG_KEY:-6c6f63616c2d6c65646765722d6c6f672d6b65792d6e6f742d7365637265742d}"
# Local only: how core knows which service is calling.
export CORE_TOKEN_EDGE_API="${CORE_TOKEN_EDGE_API:-local-only-edge-api-caller-token}"
export CORE_TOKEN_ORCHESTRATOR="${CORE_TOKEN_ORCHESTRATOR:-local-only-orchestrator-caller-token}"
export CORE_TOKEN_LOADGEN="${CORE_TOKEN_LOADGEN:-local-only-loadgen-caller-token}"
export CORE_TOKEN_SHADOW="${CORE_TOKEN_SHADOW:-local-only-shadow-caller-token}"
export TEMPORAL_ADDRESS="${TEMPORAL_ADDRESS:-localhost:7233}"
export KAFKA_BROKERS="${KAFKA_BROKERS:-localhost:9092}"
export CLICKHOUSE_URL="${CLICKHOUSE_URL-http://jwallet:local-only@localhost:8123}"
export REDIS_URL="${REDIS_URL:-redis://localhost:6379/0}"
export CORE_GRPC_ADDR="${CORE_GRPC_ADDR:-localhost:50051}" CORE_GRPC_ADDRESS="${CORE_GRPC_ADDRESS:-localhost:50051}"
export STRIPE_API_BASE="${STRIPE_API_BASE:-http://127.0.0.1:12111}"
export STRIPE_SECRET_KEY="${STRIPE_SECRET_KEY:-sk_test_stress}" STRIPE_PUBLISHABLE_KEY="${STRIPE_PUBLISHABLE_KEY:-pk_test_stress}"
export STRIPE_WEBHOOK_SECRET="${STRIPE_WEBHOOK_SECRET:-whsec_stress}"
# Production looks for undelivered Stripe events every 15 minutes; tests cannot wait for that.
export STRIPE_EVENT_BACKFILL_EVERY_SECONDS="${STRIPE_EVENT_BACKFILL_EVERY_SECONDS:-10}" STRIPE_EVENT_BACKFILL_GRACE_SECONDS="${STRIPE_EVENT_BACKFILL_GRACE_SECONDS:-3}"
export JWALLET_ALLOW_TEST_FUNDING=1 JWALLET_ALLOW_TEST_ONBOARDING=1 JWALLET_ALLOW_TEST_VERIFICATION=1 JWALLET_ALLOW_DEMO_SIGNIN=1 JWALLET_SHOW_SIGN_IN_CODES=1 WEBHOOK_ALLOW_HTTP=1 WEBHOOK_ALLOW_PRIVATE_HOSTS=1
# Load that no honest shop would see: fraud checks do all their work, but stop nothing.
export RISK_MODE="${RISK_MODE:-observe}"
export RAILS_ENV=production RAILS_FORCE_SSL=false RAILS_ASSUME_SSL=false RAILS_LOG_LEVEL=warn
export SECRET_KEY_BASE="${SECRET_KEY_BASE:-stress-only-not-a-secret-0123456789abcdef0123456789abcdef0123456789abcdef}"
export OPS_DATABASE_URL="${OPS_DATABASE_URL:-postgresql://ops_reader@localhost:26257/jwallet?sslmode=disable}"
export OPS_API_TOKEN="${OPS_API_TOKEN:-stress-ops-token}"
# Every test buyer comes from one address here.
export ADDRESS_LIMIT_MULTIPLIER="${ADDRESS_LIMIT_MULTIPLIER:-1000}"
export RATE_LIMIT_PER_SECOND="${RATE_LIMIT_PER_SECOND:-25}"
export MAIL_SECRETS_KEY="${MAIL_SECRETS_KEY:-stress-only-not-a-secret-0123456789abcdef}" JWALLET_DEMO_INBOX=1
# A push service that does not exist, for tests that turn notifications on without a real browser behind them.
export PUSH_EXTRA_HOSTS="${PUSH_EXTRA_HOSTS:-push.invalid}"
mailer_db="${MAILER_DATABASE_URL:-postgresql://mailer@localhost:26257/jwallet?sslmode=disable}"
dispatcher_db="${DISPATCHER_DATABASE_URL:-postgresql://webhook_dispatcher@localhost:26257/jwallet?sslmode=disable}"

# name -> "directory|command". Each runs in its own process group, recorded
# in $logs/<name>.pid, so --kill takes the whole group down with SIGKILL.
declare -A svc=(
  [core]="ruby/core|bundle exec bin/core"
  [settlements]="ruby/core|bundle exec bin/stripe-settlements"
  [ledger-log]="ruby/core|bundle exec bin/ledger-log"
  [reports-feed]="ruby/core|bundle exec bin/reports-feed"
  [fraud-findings]="ruby/core|bundle exec bin/fraud-findings"
  [orchestrator]="ruby/orchestrator|bundle exec bin/worker"
  [bridge-web]="ruby/stripe_bridge|bundle exec puma -p 4010 config.ru"
  [bridge-worker]="ruby/stripe_bridge|bundle exec bin/worker"
  [bridge-sweeper]="ruby/stripe_bridge|bundle exec bin/sweeper"
  [edge]="ruby/edge_api|bundle exec rails server -b 127.0.0.1 -p 3001"
  [dispatcher]="ruby/webhook_dispatcher|env DATABASE_URL=$dispatcher_db bundle exec karafka server"
  [delivery]="ruby/webhook_dispatcher|env DATABASE_URL=$dispatcher_db bundle exec bin/deliver"
  [mail-consumer]="ruby/mailer|env DATABASE_URL=$mailer_db bundle exec karafka server"
  [mail-sender]="ruby/mailer|env DATABASE_URL=$mailer_db bundle exec bin/sender"
  [core-broken]="ruby/core|env CORE_GRPC_PORT=50053 bundle exec ruby ../../test/correctness/broken_core.rb"
  [core-2]="ruby/core|env CORE_GRPC_PORT=50052 bundle exec bin/core"
  [core-shared-broken]="ruby/core|env CORE_GRPC_PORT=50054 bundle exec ruby ../../test/features/broken_core.rb"
  [edge-2]="ruby/edge_api|bundle exec rails server -b 127.0.0.1 -p 3002 -P tmp/pids/server-2.pid"
  [dispatcher-2]="ruby/webhook_dispatcher|env DATABASE_URL=$dispatcher_db bundle exec karafka server"
  [delivery-2]="ruby/webhook_dispatcher|env DATABASE_URL=$dispatcher_db bundle exec bin/deliver"
)
order=(core settlements ledger-log reports-feed orchestrator bridge-worker bridge-web bridge-sweeper edge dispatcher delivery mail-consumer mail-sender)

wait_port() { timeout "${2:-90}" bash -c "until (echo > /dev/tcp/127.0.0.1/$1) 2>/dev/null; do sleep 1; done"; }

kill_svc() {
  local pidfile="$logs/$1.pid"
  [ -f "$pidfile" ] || return 0
  local group; group="$(cat "$pidfile")"
  kill -9 -- "-$group" 2>/dev/null || true
  # Until the last process is gone its port still answers, and the next copy would look ready too soon.
  for _ in $(seq 1 50); do ps -eo pgid=,stat= | awk -v g="$group" '$1 == g && $2 !~ /^Z/ { up = 1 } END { exit !up }' || break; sleep 0.1; done
  rm -f "$pidfile"
  case $1 in
    edge) rm -f "$root/ruby/edge_api/tmp/pids/server.pid" ;;
    edge-2) rm -f "$root/ruby/edge_api/tmp/pids/server-2.pid" ;;
  esac
}

launch() {
  IFS='|' read -r dir cmd <<< "${svc[$1]}"
  # setsid -f: a new session and process group whose id the child records itself.
  (cd "$root/$dir" && setsid -f bash -c "echo \$\$ > '$logs/$1.pid'; exec $cmd" >> "$logs/$1.log" 2>&1 < /dev/null)
  for _ in $(seq 1 50); do [ -s "$logs/$1.pid" ] && break; sleep 0.1; done
}

start_svc() {
  kill_svc "$1"
  launch "$1"
  case $1 in
    core) wait_port 50051 ;;
    core-2) wait_port 50052 ;;
    core-broken) wait_port 50053 ;;
    core-shared-broken) wait_port 50054 ;;
    # stripe-bridge connects to Temporal at boot and exits if it is not ready yet.
    bridge-web) for _ in $(seq 1 30); do wait_port 4010 10 && break; launch "$1"; done ;;
    edge) wait_port 3001 120 ;;
    edge-2) wait_port 3002 120 ;;
  esac
}

case "${1:-}" in
  --kill) shift; for s in "$@"; do kill_svc "$s"; done; exit 0 ;;
  --signal) kill "-$2" -- "-$(cat "$logs/$3.pid")"; exit 0 ;;
  --run) shift; cd "$root/ruby/core"; exec "$@" ;;
  --keys)
    for name in "Stress Shop A" "Stress Shop B"; do
      (cd "$root/ruby/edge_api" && NAME="$name" bundle exec rails jwallet:merchant) | tee -a "$logs/merchants.txt"
    done
    a=$(awk '/secret key:/ {print $3}' "$logs/merchants.txt" | tail -2 | head -1)
    b=$(awk '/secret key:/ {print $3}' "$logs/merchants.txt" | tail -1)
    printf 'STRESS_EDGE_URL=http://127.0.0.1:3001\nSTRESS_MERCHANT_KEY_A=%s\nSTRESS_MERCHANT_KEY_B=%s\nOPS_API_TOKEN=%s\n' \
      "$a" "$b" "$OPS_API_TOKEN" > "$logs/env"
    exit 0 ;;
esac

targets=("$@")
[ ${#targets[@]} -eq 0 ] && targets=("${order[@]}")
for s in "${targets[@]}"; do start_svc "$s"; done
echo "started: ${targets[*]}"
