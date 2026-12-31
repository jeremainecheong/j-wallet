#!/usr/bin/env bash
# Three cells of jwallet on one machine: each has a database, a core and a mover of its own.
#
#   test/cells/run.sh up                     three databases (4 min the first time, then 15 s)
#   test/cells/run.sh specs                  the specs that need them (1 min)
#   test/cells/run.sh break [REPORT.json]    break one cell in three ways: do the others notice?
#   test/cells/run.sh busy [REPORT.json]     overload one cell: do shops leave by themselves?
#   test/cells/run.sh down                   delete the databases
#
# Needs Docker, and the gems of ruby/core. RUBY is the command that starts ruby, if yours
# runs elsewhere, for example RUBY="docker exec -w /app ... ruby". drill.rb has the sizes.
set -euo pipefail
cd "$(dirname "$0")/../.."

cells=(a b c)
image="$(sed -n 's/^ *image: *\(cockroachdb\/cockroach:[^ ]*\).*/\1/p' deploy/compose/docker-compose.yml | head -1)"
export CELL_DATABASES="" CELL_METRICS=""
for i in "${!cells[@]}"; do
  CELL_DATABASES+="${cells[i]}=postgresql://ruby_core@localhost:$((26457 + i))/jwallet?sslmode=disable "
  CELL_METRICS+="${cells[i]}=http://localhost:$((8181 + i))/_status/vars "
done
export JWALLET_FIELD_KEYS="${JWALLET_FIELD_KEYS:-local:6c6f63616c2d6f6e6c792d6e6f742d612d7365637265742d6b65792d30303031}"
export WEBHOOK_SECRET_KEYS="${WEBHOOK_SECRET_KEYS:-local:6c6f63616c2d776562686f6f6b2d6b6579732d6e6f742d612d73656372657431}"
export MAIL_SECRETS_KEY="${MAIL_SECRETS_KEY:-drill-only-not-a-secret-0123456789}"
export BUNDLE_GEMFILE="${BUNDLE_GEMFILE:-$PWD/ruby/core/Gemfile}"

start() { # name volume [docker options]
  local name="$1" volume="$2"
  shift 2
  docker run -d --name "${name}" -v "${volume}:/cockroach/cockroach-data" "$@" "${image}" \
    start-single-node --insecure --cache=384MiB --max-sql-memory=384MiB >/dev/null
  until docker exec "${name}" ./cockroach sql --insecure -e "SELECT 1" >/dev/null 2>&1; do sleep 0.5; done
}

# An empty jwallet database, kept for as long as nothing under db/ changes.
template() {
  template="jwallet-cell-$(cat db/migrations/*.sql db/seeds/*.sql db/live_moves.sql <(echo "${image}") | sha256sum | cut -c1-12)"
  if docker volume inspect "${template}" >/dev/null 2>&1; then return; fi
  echo "making an empty database to copy (about 4 minutes, once)"
  docker rm -f jwallet-cell-template >/dev/null 2>&1 || true
  docker volume rm "${template}-unfinished" >/dev/null 2>&1 || true
  start jwallet-cell-template "${template}-unfinished"
  export COCKROACH_EXEC="docker exec -i jwallet-cell-template"
  { db/migrate.sh && db/migrate.sh seeds; } >/tmp/jwallet-cell-template.log 2>&1 || { tail -20 /tmp/jwallet-cell-template.log; exit 1; }
  docker exec -i jwallet-cell-template ./cockroach sql --insecure < db/live_moves.sql >/dev/null 2>&1
  docker stop jwallet-cell-template >/dev/null
  docker rm jwallet-cell-template >/dev/null
  copy_volume "${template}-unfinished" "${template}"
  docker volume rm "${template}-unfinished" >/dev/null
}
copy_volume() { docker run --rm -v "$1:/from:ro" -v "$2:/to" --entrypoint sh "${image}" -c 'cp -a /from/. /to/'; }

down() {
  for cell in "${cells[@]}"; do
    docker rm -f "jwallet-cell-${cell}" >/dev/null 2>&1 || true
    docker volume rm "jwallet-cell-${cell}" >/dev/null 2>&1 || true
  done
}

case "${1:-}" in
  up)
    template
    down
    jobs=()
    for i in "${!cells[@]}"; do
      name="jwallet-cell-${cells[i]}"
      { copy_volume "${template}" "${name}" &&
        start "${name}" "${name}" --cpus "${CELL_CPUS:-1}" -p "$((26457 + i)):26257" -p "$((8181 + i)):8080" &&
        echo "cell ${cells[i]} is ready"; } &
      jobs+=($!)
    done
    for job in "${jobs[@]}"; do wait "${job}"; done
    ;;
  break | busy) ${RUBY:-ruby} test/cells/drill.rb "$@" ;;
  specs)
    export CELL=a
    DATABASE_URL="$(tr ' ' '\n' <<<"${CELL_DATABASES}" | sed -n 's/^a=//p')"
    export DATABASE_URL
    cd ruby/core && bundle exec rspec --pattern 'packs/placement/spec/cells/*_spec.rb'
    ;;
  down) down ;;
  *) sed -n '2,13p' "$0"; exit 2 ;;
esac
