#!/usr/bin/env bash
# CockroachDB backups: every table, user and setting, to S3.
#
#   backup.sh schedule        full backup daily, changes every 15 minutes
#   backup.sh now             full backup, now
#   backup.sh list
#   backup.sh check           restore the newest backup beside the live database,
#                             check the ledger in it, then delete the copy
#   backup.sh restore [TIME]  replace the live data with the backup, as it was at
#                             TIME (UTC, '2026-12-29 08:00:00'; default newest).
#                             The replaced data stays on the volume.
#
# BACKUP_URI is any CockroachDB storage URI, for example
#   s3://my-bucket/cockroach?AUTH=implicit&AWS_REGION=us-east-1
# Not backed up: Temporal's history and Kafka (what a restore does about them:
# docs/runbooks/restore-the-database.md).
source "$(dirname "$0")/lib.sh"
: "${BACKUP_URI:?set BACKUP_URI, for example s3://bucket/cockroach?AUTH=implicit}"
[[ "${BACKUP_URI}" != *"'"* ]] || { echo "BACKUP_URI may not contain a quote" >&2; exit 1; }

flags="$(database_flags)"
sql() { kc exec -i cockroach-0 -c cockroach -- ./cockroach sql ${flags:+"${flags}"} "$@"; }
scalar() { sql --format=tsv -e "$1" | tail -n 1; }

# The number of rows that break a rule of the ledger; must be 0.
ledger_problems() { # database
  local shards=""
  # Backups from before migration 0160 have no shards.
  [[ "$(scalar "SELECT count(*) FROM $1.information_schema.tables WHERE table_name = 'balance_shards';")" == 0 ]] ||
    shards="UNION ALL SELECT ledger_account_id, amount FROM $1.ledger.balance_shards"
  scalar "SELECT
    (SELECT count(*) FROM (SELECT 1 FROM $1.ledger.postings GROUP BY journal_id, currency HAVING sum(amount) <> 0)) +
    (SELECT count(*) FROM
       (SELECT ledger_account_id, sum(amount) AS total
        FROM (SELECT ledger_account_id, amount FROM $1.ledger.balances ${shards}) GROUP BY 1) AS b
       FULL JOIN (SELECT ledger_account_id, sum(amount) AS total FROM $1.ledger.postings GROUP BY 1) AS p USING (ledger_account_id)
       WHERE coalesce(b.total, 0) <> coalesce(p.total, 0));"
}

# The backup that holds TIME. The 15-minute additions belong to one of the full
# backups started before it, usually the last; a full one also holds some history
# from before it started, so the next one is tried too.
backup_holding() { # 'YYYY-MM-DD HH:MM:SS'
  local path started before="" after=""  # before: newest first
  while read -r path; do
    # /2026/12/29-083650.31 -> 2026-12-29 08:36:50
    started="$(sed -E 's#^/([0-9]{4})/([0-9]{2})/([0-9]{2})-([0-9]{2})([0-9]{2})([0-9]{2}).*#\1-\2-\3 \4:\5:\6#' <<<"${path}")"
    if [[ "${started}" > "$1" ]]; then after="${path}"; break; fi
    before="${path} ${before}"
  done < <(sql --format=tsv -e "SHOW BACKUPS IN '${BACKUP_URI}';" | grep -E '^/[0-9]{4}/' | sort)
  for path in ${before} ${after}; do
    if covers "${path}" "$1"; then echo "${path}"; return 0; fi
  done
  echo "no backup holds $1 UTC; changes reach the backup up to 15 minutes later" >&2
  return 1
}
# Whether PATH can restore TIME: asks CockroachDB to, for the table definitions
# only, into a database that is then dropped.
covers() { # path time
  local try
  try="restore_try_$(date -u +%Y%m%d%H%M%S)"
  sql -e "RESTORE DATABASE jwallet FROM '$1' IN '${BACKUP_URI}' AS OF SYSTEM TIME '$2+00:00' WITH new_db_name = '${try}', schema_only;" >/dev/null 2>&1 || return 1
  sql -e "DROP DATABASE ${try} CASCADE;" >/dev/null 2>&1
}

schedule() {
  sql -e "CREATE SCHEDULE IF NOT EXISTS jwallet_backup FOR BACKUP INTO '${BACKUP_URI}' WITH revision_history
    RECURRING '*/15 * * * *' FULL BACKUP '@daily'
    WITH SCHEDULE OPTIONS first_run = 'now', on_execution_failure = 'retry', ignore_existing_backups;"
}

check() {
  local copy problems started
  copy="restore_check_$(date -u +%Y%m%d%H%M%S)"
  started=${SECONDS}
  sql -e "RESTORE DATABASE jwallet FROM LATEST IN '${BACKUP_URI}' WITH new_db_name = '${copy}';" >/dev/null
  problems="$(ledger_problems "${copy}")"
  scalar "SELECT 'restored ' || (SELECT count(*) FROM ${copy}.ledger.journals)::STRING || ' journals, newest '
    || coalesce((SELECT max(created_at) FROM ${copy}.ledger.journals)::STRING, 'none');"
  sql -e "DROP DATABASE ${copy} CASCADE;" >/dev/null
  echo "ledger problems: ${problems}, took $((SECONDS - started))s"
  [[ "${problems}" == "0" ]]
}

restore() {
  local at="${1:-}" as_of="" from=LATEST stamp live problems
  live="$(kc get configmap jwallet-live -o jsonpath='{.data.tag}')"
  if [[ -n "${at}" ]]; then
    [[ "${at}" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}\ [0-9]{2}:[0-9]{2}:[0-9]{2}$ ]] || { echo "TIME must look like '2026-12-29 08:00:00' (UTC)" >&2; exit 1; }
    from="$(backup_holding "${at}")"
    from="'${from}'"
    as_of="AS OF SYSTEM TIME '${at}+00:00'"
  fi
  # Fail before touching anything if the backup cannot be read.
  sql -e "SHOW BACKUP FROM ${from} IN '${BACKUP_URI}';" >/dev/null
  stamp="$(date -u +%Y%m%d%H%M%S)"

  echo "== stopping services"
  kc scale deployment -l jwallet.dev/tier=app --replicas=0 >/dev/null
  # Stop the old schedule writing into the backup being restored.
  sql -e "PAUSE SCHEDULES SELECT id FROM [SHOW SCHEDULES] WHERE label = 'jwallet_backup';" >/dev/null || true

  echo "== setting the current data aside (before-restore-${stamp})"
  kc scale statefulset/cockroach --replicas=0 >/dev/null
  kc wait pod/cockroach-0 --for=delete --timeout=120s >/dev/null || true
  kc delete pod cockroach-set-aside --ignore-not-found >/dev/null
  kc apply -f - >/dev/null <<YAML
apiVersion: v1
kind: Pod
metadata:
  name: cockroach-set-aside
spec:
  restartPolicy: Never
  containers:
    - name: mv
      image: $(kc get statefulset cockroach -o jsonpath='{.spec.template.spec.containers[0].image}')
      command:
        - bash
        - -ec
        - |
          cd /data
          shopt -s dotglob nullglob extglob
          mkdir "before-restore-${stamp}"
          mv !(before-restore-*) "before-restore-${stamp}/"
      volumeMounts:
        - { name: data, mountPath: /data }
  volumes:
    - name: data
      persistentVolumeClaim: { claimName: data-cockroach-0 }
YAML
  kc wait pod/cockroach-set-aside --for=jsonpath='{.status.phase}'=Succeeded --timeout=120s >/dev/null
  kc delete pod cockroach-set-aside >/dev/null

  echo "== restoring"
  kc scale statefulset/cockroach --replicas=1 >/dev/null
  kc rollout status statefulset/cockroach --timeout=300s >/dev/null
  sql -e "RESTORE FROM ${from} IN '${BACKUP_URI}' ${as_of};"
  problems="$(ledger_problems jwallet)"
  echo "ledger problems: ${problems}"
  [[ "${problems}" == "0" ]] || { echo "the restored ledger does not balance; services left stopped" >&2; exit 1; }
  # Applies migrations newer than the backup and recreates the changefeeds.
  "$(dirname "$0")/migrate.sh"
  # The users came back with the data, and with passwords that Vault has replaced since.
  [[ -n "${flags}" ]] || "$(dirname "$0")/vault.sh" setup
  # The restored cluster has a new identity and may not add to the old one's
  # backups, so start over: a new schedule begins with a full backup.
  sql -e "DROP SCHEDULES SELECT id FROM [SHOW SCHEDULES] WHERE label = 'jwallet_backup';" >/dev/null
  schedule >/dev/null

  echo "== starting services"
  "$(dirname "$0")/release.sh" rollback "${live}"
}

case "${1:-}" in
  schedule) schedule ;;
  now) sql -e "BACKUP INTO '${BACKUP_URI}' WITH revision_history;" ;;
  list) sql --format=table -e "SHOW BACKUPS IN '${BACKUP_URI}';" ;;
  check) check ;;
  restore) restore "${2:-}" ;;
  *) sed -n '2,/^source/p' "$0" | sed -e '/^source/d' -e 's/^# \{0,1\}//'; exit 1 ;;
esac
