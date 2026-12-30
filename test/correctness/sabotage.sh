#!/usr/bin/env bash
# Puts one well-known mistake at a time into a real core and expects `jwallet-loadgen torture` to say WRONG.
#
# Works on a copy of the database, because broken books stay broken. Needs the three database servers of `make copies`.
#
#   test/correctness/sabotage.sh                 # all mistakes
#   test/correctness/sabotage.sh lost_update     # one
set -euo pipefail
cd "$(dirname "$0")/../.."

servers="${SERVERS:-172.30.77.11:26257,172.30.77.12:26257,172.30.77.13:26257}"
url="postgresql://root@$servers/jwallet_broken?sslmode=disable"
sql() { docker exec -i "${COCKROACH:-jwallet-copies-db-1-1}" ./cockroach sql --insecure --format=tsv "$@"; }
# How to run stack.sh; a prefix such as "docker exec -e MISTAKE -e DATABASE_URL rubyapps /app/test/stress/stack.sh".
read -r -a stack <<< "${STACK:-test/stress/stack.sh}"
read -r -a loadgen <<< "${LOADGEN:-uv --directory python run jwallet-loadgen}"

mistakes=("$@")
[ $# -gt 0 ] || mistakes=(key_later forgotten_refusal old_balance lost_update group_one_balance group_mixed_up group_no_keys)

sql -e "DROP DATABASE IF EXISTS jwallet_broken CASCADE" \
  -e "BACKUP DATABASE jwallet INTO 'nodelocal://1/sabotage'" \
  -e "RESTORE DATABASE jwallet FROM LATEST IN 'nodelocal://1/sabotage' WITH new_db_name = 'jwallet_broken'" > /dev/null
trap 'MISTAKE= "${stack[@]}" --kill core-broken; sql -e "DROP DATABASE IF EXISTS jwallet_broken CASCADE" > /dev/null' EXIT

missed=0
for mistake in "${mistakes[@]}"; do
  MISTAKE="$mistake" DATABASE_URL="$url" "${stack[@]}" core-broken > /dev/null
  rush=(); [[ $mistake != group_* ]] || rush=(--rush)
  if said="$("${loadgen[@]}" torture "${rush[@]}" --db "$url" --target localhost:50053 --duration "${SECONDS_EACH:-12}" --seeds 1 --only-history 2>&1)"; then
    echo "MISSED  $mistake"
    missed=1
  elif grep -q WRONG <<< "$said"; then
    echo "caught  $mistake: $(grep -c '^- WRONG' <<< "$said") complaints, such as: $(grep -m1 '^- WRONG' <<< "$said" | cut -c10-260)"
  else
    echo "FAILED  $mistake: $(tail -1 <<< "$said")"
    missed=1
  fi
done
exit "$missed"
