#!/usr/bin/env bash
# Moves a busy shop between two CockroachDB clusters while customers pay it.
#
#   test/move/run.sh up                     two clusters in memory, beside the usual database (1 min)
#   test/move/run.sh calm [REPORT.json]     round trips: does anyone notice?
#   test/move/run.sh kills [REPORT.json]    the same while the mover and core are killed
#   test/move/run.sh specs                  the specs that need two clusters
#   test/move/run.sh down                   delete the clusters
#
# Needs Docker, and the gems of ruby/core. RUBY is the command that starts ruby, if yours
# runs elsewhere, for example RUBY="docker exec -w /app ... ruby". drill.rb has the sizes.
set -euo pipefail
cd "$(dirname "$0")/../.."

names=(jwallet-move-home jwallet-move-second)
ports=(26357 26358)
image="$(sed -n 's/^ *image: *\(cockroachdb\/cockroach:[^ ]*\).*/\1/p' deploy/compose/docker-compose.yml | head -1)"
export DATABASE_URL="postgresql://ruby_core@localhost:${ports[0]}/jwallet?sslmode=disable"
export SECOND_DATABASE_URL="postgresql://ruby_core@localhost:${ports[1]}/jwallet?sslmode=disable"
export JWALLET_FIELD_KEYS="${JWALLET_FIELD_KEYS:-local:6c6f63616c2d6f6e6c792d6e6f742d612d7365637265742d6b65792d30303031}"
export WEBHOOK_SECRET_KEYS="${WEBHOOK_SECRET_KEYS:-local:6c6f63616c2d776562686f6f6b2d6b6579732d6e6f742d612d73656372657431}"
export MAIL_SECRETS_KEY="${MAIL_SECRETS_KEY:-drill-only-not-a-secret-0123456789}"
export BUNDLE_GEMFILE="${BUNDLE_GEMFILE:-$PWD/ruby/core/Gemfile}"

make_one() {
  local name="$1" port="$2"
  docker run -d --name "${name}" --cpus 2 -p "${port}:26257" "${image}" \
    start-single-node --insecure --store=type=mem,size=3GiB >/dev/null
  until docker exec "${name}" ./cockroach sql --insecure -e "SELECT 1" >/dev/null 2>&1; do sleep 0.5; done
  export COCKROACH_EXEC="docker exec -i ${name}"
  local log="/tmp/${name}.log"
  { db/migrate.sh && db/migrate.sh seeds; } >"${log}" 2>&1 || { tail -20 "${log}"; return 1; }
  docker exec -i "${name}" ./cockroach sql --insecure < db/live_moves.sql >/dev/null
  echo "${name} is ready on port ${port}"
}

case "${1:-}" in
  up)
    jobs=()
    for i in 0 1; do make_one "${names[i]}" "${ports[i]}" & jobs+=($!); done
    for job in "${jobs[@]}"; do wait "${job}"; done
    ;;
  calm | kills) ${RUBY:-ruby} test/move/drill.rb "$@" ;;
  specs) (cd ruby/core && bundle exec rspec --pattern 'packs/placement/spec/*_spec.rb') ;;
  down) docker rm -f "${names[@]}" ;;
  *) sed -n '2,13p' "$0"; exit 2 ;;
esac
