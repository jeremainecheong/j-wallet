#!/usr/bin/env bash
# Starts an engine of its own in a folder of its own, and lets people pay as fast as they can. For docs/scorecard.md.
# PY=3.14 runs the engine on the usual Python instead of the free-threaded one.
set -euo pipefail
cd "$(dirname "$0")/../.."
folder=$(mktemp -d "$HOME/engine-bench-XXXX") # not /tmp: that is often memory
port=7171
UV_PROJECT_ENVIRONMENT=${UV_PROJECT_ENVIRONMENT:-.venv} uv sync -q --python "${PY:-3.14t}"
uv run -q --no-sync jwallet-engine serve "$folder" --port $port &
engine=$!
trap 'pkill -P $engine || true; kill $engine 2>/dev/null || true; rm -rf "$folder"' EXIT
sleep 3
uv run -q --no-sync jwallet-engine bench --port $port --connections 300 --each 1 --seconds "${SECONDS_EACH:-8}"
uv run -q --no-sync jwallet-engine bench --port $port --connections 8 --each 1000 --seconds "${SECONDS_EACH:-8}"
