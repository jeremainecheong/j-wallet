#!/usr/bin/env bash
# Attacks our own books: starts an empty database, writes a few thousand payments, seals them with the real process,
# and then changes the past in every way we could think of, with full rights on the database. Prints who noticed what
# and fails if anybody missed something. About four minutes, most of it a new database; the local stack can stay up.
#
#   RUBY      how to run ruby in ruby/core, with the variables below passed on (default: ruby)
#   PAYMENTS  how many (3000)
set -euo pipefail
cd "$(dirname "$0")/../.."

name="jwallet-attack-$$"
port="${PORT:-26280}"
image="$(sed -n 's/.*image: \(cockroachdb\/cockroach:[^ ]*\).*/\1/p' deploy/compose/docker-compose.yml | head -n 1)"
log="$(mktemp)"
trap 'docker rm -f "${name}" >/dev/null; rm -f "${log}"' EXIT
docker run -d --name "${name}" -p "${port}:26257" "${image}" start-single-node --insecure --store=type=mem,size=2GiB >/dev/null
export COCKROACH_EXEC="docker exec -i ${name}"
for _ in $(seq 60); do
  ${COCKROACH_EXEC} ./cockroach sql --insecure -e "SELECT 1" >/dev/null 2>&1 && break
  sleep 1
done
for directory in migrations seeds; do
  db/migrate.sh "${directory}" >"${log}" 2>&1 || { grep -A3 ERROR "${log}"; exit 1; }
done

at() { echo "postgresql://$1@localhost:${port}/jwallet?sslmode=disable"; }
DATABASE_URL="$(at ruby_core)" ADMIN_DATABASE_URL="$(at root)" RECON_DATABASE_URL="$(at python_recon)"
export DATABASE_URL ADMIN_DATABASE_URL RECON_DATABASE_URL
export LEDGER_LOG_KEY="${LEDGER_LOG_KEY:-6c6f63616c2d6c65646765722d6c6f672d6b65792d6e6f742d7365637265742d}"
export RUBY="${RUBY:-ruby}" BOOKS=../../test/ledger_log/books.rb

cd ruby/core
echo "writing ${PAYMENTS:-3000} payments" >&2
${RUBY} "${BOOKS}" write "${PAYMENTS:-3000}"
echo "sealing them" >&2
${RUBY} -e 'child = spawn("bin/ledger-log", out: File::NULL); sleep 15; Process.kill("TERM", child); Process.wait(child)'
cd ../../python
uv run -q ../test/ledger_log/attack.py
