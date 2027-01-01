#!/usr/bin/env bash
# Starts the changefeeds in db/changefeeds that do not exist yet, one for each Kafka topic, and
# leaves the others alone. Runs like db/migrate.sh, and as often as you like.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
sql() {
  if [[ -n "${COCKROACH_EXEC:-}" ]]; then
    # shellcheck disable=SC2086 # a command prefix, split on purpose
    ${COCKROACH_EXEC} ./cockroach sql ${COCKROACH_SECURITY---insecure} "$@"
  else
    docker compose -f "${here}/../deploy/compose/docker-compose.yml" exec -T cockroach ./cockroach sql --insecure "$@"
  fi
}

# A paused feed is somebody's decision, so it counts as there.
there="$(sql --format=tsv -e "SELECT full_table_names, description FROM [SHOW CHANGEFEED JOBS]
                               WHERE status NOT IN ('failed', 'canceled', 'succeeded')" </dev/null)"
for file in "${here}"/changefeeds/*.sql; do
  topic="$(grep -o 'topic_name=[a-z0-9.-]*' "${file}")"
  if grep -qF -- "${topic}" <<<"${there}"; then
    echo "${topic#*=}: already there"
  else
    # Every feed needs this, and setting it again changes nothing.
    { echo "SET CLUSTER SETTING kv.rangefeed.enabled = true;"; cat "${file}"; } | sql >/dev/null
    echo "${topic#*=}: started"
  fi
done
