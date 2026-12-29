#!/usr/bin/env bash
# Shows that every migration can run on a live jwallet: reads them for changes that would break
# the running version (check.py), then runs each one twice on an empty database of its own, as
# if the first run had been cut off at the very end. About three minutes; the local stack can stay up.
set -euo pipefail
cd "$(dirname "$0")"

python3 test_check.py
python3 check.py

name="jwallet-check-migrations-$$"
image="$(sed -n 's/.*image: \(cockroachdb\/cockroach:[^ ]*\).*/\1/p' ../deploy/compose/docker-compose.yml | head -n 1)"
trap 'docker rm -f "${name}" >/dev/null' EXIT
docker run -d --name "${name}" "${image}" start-single-node --insecure --store=type=mem,size=2GiB >/dev/null
export COCKROACH_EXEC="docker exec -i ${name}"
for _ in $(seq 60); do
  ${COCKROACH_EXEC} ./cockroach sql --insecure -e "SELECT 1" >/dev/null 2>&1 && break
  sleep 1
done
TWICE=1 ./migrate.sh migrations 2>&1 | grep -E "^applying|ERROR|SQLSTATE|DETAIL|HINT"
TWICE=1 ./migrate.sh seeds 2>&1 | grep -E "^applying|ERROR|SQLSTATE|DETAIL|HINT"
[[ -z "$(PENDING_ONLY=1 ./migrate.sh 2>/dev/null)" ]]
echo "every migration is safe on a live system and can be run again"
