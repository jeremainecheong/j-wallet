#!/usr/bin/env bash
# Starts an engine of its own in a folder of its own, and lets people pay as fast as they can. For docs/scorecard.md.
# A copier runs beside it, on the same machine and the same disk: every record is written and synced twice.
# ALONE=1 leaves the copier out. PY=3.14 runs all on the usual Python instead of the free-threaded one.
set -euo pipefail
cd "$(dirname "$0")/../.."
folder=$(mktemp -d "$HOME/engine-bench-XXXX") # not /tmp: that is often memory
port=7171
UV_PROJECT_ENVIRONMENT=${UV_PROJECT_ENVIRONMENT:-.venv} uv sync -q --python "${PY:-3.14t}"
run="uv run -q --no-sync jwallet-engine"
$run serve "$folder/engine" --port $port ${ALONE:+--alone} &
programs=$!
if [ -z "${ALONE:-}" ]; then
  $run copy "$folder/copy" --port $port &
  programs="$programs $!"
fi
trap 'for it in $programs; do pkill -P $it || true; kill $it 2>/dev/null || true; done; rm -rf "$folder"' EXIT
sleep 3
$run bench --port $port --connections 300 --each 1 --seconds "${SECONDS_EACH:-8}"
$run bench --port $port --connections 8 --each 1000 --seconds "${SECONDS_EACH:-8}"
