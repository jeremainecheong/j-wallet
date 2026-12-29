#!/usr/bin/env bash
# Starts J-Wallet's app processes for the end-to-end tests, against the Stripe
# fake: core, orchestrator worker, stripe_bridge (webhooks + worker), edge_api.
# Needs CockroachDB and Temporal up (make up/migrate/seed), Ruby gems
# installed, and uv. Logs go to $E2E_LOG_DIR (default /tmp/e2e).
# Writes $E2E_LOG_DIR/env with E2E_EDGE_URL and E2E_MERCHANT_KEY for the tests.
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
logs="${E2E_LOG_DIR:-/tmp/e2e}"
mkdir -p "$logs"

export DATABASE_URL="${DATABASE_URL:-postgresql://ruby_core@localhost:26257/jwallet?sslmode=disable}"
export JWALLET_FIELD_KEYS="${JWALLET_FIELD_KEYS:-local:6c6f63616c2d6f6e6c792d6e6f742d612d7365637265742d6b65792d30303031}"
export WEBHOOK_SECRET_KEYS="${WEBHOOK_SECRET_KEYS:-local:6c6f63616c2d776562686f6f6b2d6b6579732d6e6f742d612d73656372657431}"
# Local only: how core knows which service is calling.
export CORE_TOKEN_EDGE_API="${CORE_TOKEN_EDGE_API:-local-only-edge-api-caller-token}"
export CORE_TOKEN_ORCHESTRATOR="${CORE_TOKEN_ORCHESTRATOR:-local-only-orchestrator-caller-token}"
export CORE_TOKEN_LOADGEN="${CORE_TOKEN_LOADGEN:-local-only-loadgen-caller-token}"
export TEMPORAL_ADDRESS="${TEMPORAL_ADDRESS:-localhost:7233}"
export STRIPE_SECRET_KEY=sk_test_e2e
export STRIPE_WEBHOOK_SECRET=whsec_e2e
export STRIPE_API_BASE=http://127.0.0.1:12111
export ADDRESS_LIMIT_MULTIPLIER="${ADDRESS_LIMIT_MULTIPLIER:-1000}" # every test buyer comes from one address
export JWALLET_ALLOW_DEMO_SIGNIN=1 JWALLET_SHOW_SIGN_IN_CODES=1
export MAIL_SECRETS_KEY=e2e-only-not-a-secret-0123456789abcdef
export RAILS_ENV=development

wait_port() { timeout "${2:-60}" bash -c "until (echo > /dev/tcp/127.0.0.1/$1) 2>/dev/null; do sleep 1; done"; }
start() { local dir=$1 name=$2; shift 2; (cd "$root/$dir" && nohup "$@" >> "$logs/$name.log" 2>&1 &); }

if ! (echo > /dev/tcp/127.0.0.1/12111) 2>/dev/null; then
  (cd "$root/python" && nohup uv run --python 3.14 stripe-fake --port 12111 \
    --webhook-url http://127.0.0.1:4010/stripe/webhooks --webhook-secret "$STRIPE_WEBHOOK_SECRET" \
    >> "$logs/stripe-fake.log" 2>&1 &)
fi
start ruby/core core bundle exec bin/core
wait_port 12111
wait_port 50051
start ruby/stripe_bridge stripe-bridge-worker bundle exec bin/worker
start ruby/stripe_bridge stripe-bridge-web bundle exec puma -p 4010 config.ru
start ruby/orchestrator orchestrator-worker bundle exec bin/worker
start ruby/edge_api edge-api bundle exec rails server -p 3001
wait_port 4010 90
wait_port 3001 90

key=$(cd "$root/ruby/edge_api" && NAME="E2E Shop" bundle exec rails jwallet:merchant | awk '/secret key:/ {print $3}')
printf 'E2E_EDGE_URL=http://127.0.0.1:3001\nE2E_MERCHANT_KEY=%s\n' "$key" > "$logs/env"
echo "stack up; env in $logs/env"
