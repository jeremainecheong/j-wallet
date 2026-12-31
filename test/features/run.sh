#!/usr/bin/env bash
# Measures how fast a feature switch works: run.sh [stop|heal|cost], or all three. See README.md.
set -euo pipefail
cd "$(dirname "$0")/../.."

export DATABASE_URL="${DATABASE_URL:-postgresql://ruby_core@localhost:26257/jwallet?sslmode=disable}"
export JWALLET_FIELD_KEYS="${JWALLET_FIELD_KEYS:-local:6c6f63616c2d6f6e6c792d6e6f742d612d7365637265742d6b65792d30303031}"
export CORE_TOKEN_EDGE_API="${CORE_TOKEN_EDGE_API:-local-only-edge-api-caller-token}" JWALLET_ALLOW_TEST_FUNDING=1

services=(core core-2 core-shared-broken)
trap 'test/stress/stack.sh --kill "${services[@]}"' EXIT
test/stress/stack.sh "${services[@]}"
cd ruby/core
for part in "${@:-stop heal cost}"; do
  for one in ${part}; do
    echo "== ${one}"
    bundle exec ruby ../../test/features/drill.rb "${one}"
  done
done
