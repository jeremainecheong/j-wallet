# Reports

Shops' reports are read from ClickHouse, a copy of the ledger that `core-reports-feed` keeps ([decision
0032](../architecture/0032-reports-from-clickhouse.md)). When the copy is unavailable, delayed or incorrect, reports are read from
CockroachDB instead. They are still correct, only slower, so none of this is urgent and no money is involved.

Check **Infrastructure** in Grafana first, "The reports' copy", and `kubectl -n jwallet logs deployment/core-reports-feed`.

## ReportsCopyBehind

**Means.** Nothing has reached ClickHouse for five minutes. Reports of busy shops take seconds, not milliseconds.

**Confirm.** `SELECT * FROM reports.positions` shows the timestamp up to which data is loaded. `SHOW CHANGEFEED JOBS` must list
one with sink `external://journals_topic` that is `running`.

**Do.** The feed resumes automatically when Kafka, ClickHouse and the database are back; no data is lost in the meantime. A
cancelled changefeed is recreated within ten seconds. A paused one is not resumed, because it was paused deliberately: `RESUME JOB
<id>`. `CHANGEFEED` errors in the log: `SET CLUSTER SETTING kv.rangefeed.enabled = true`.

## ReportsCopyDiffers

**Means.** Every shop's copy is compared with the ledger's balances in turn, 200 shops every half minute. For this shop they did
not match. Its copy was deleted immediately and is being reloaded, and its reports are read from CockroachDB in the meantime.

**Confirm.** `reports_feed.differs` in the log has the shop and both figures.

**Do.** Nothing for the shop. Find the cause: rows written to ClickHouse manually, a database restore, or a new kind of ledger
entry that is counted differently in `Reports::Analytics::Rows`? After the third mismatch the feed uses CockroachDB for this shop
until it is restarted. Never correct rows in ClickHouse manually.

## ReportsCopyRefused

**Means.** ClickHouse is running but returns errors or takes more than three seconds, so reports are queried twice.

**Confirm.** `kubectl -n jwallet logs statefulset/clickhouse`. `MEMORY_LIMIT_EXCEEDED` means its limit
(`deploy/clickhouse/small.xml`) is too low for the largest shop.

**Do.** Raise `max_server_memory_usage` and the pod's limit together. To disable ClickHouse temporarily, remove `CLICKHOUSE_URL`
from core and restart it.

## Rebuilding the copy

This is always safe: ClickHouse contains no data that is not in the ledger. Do it after [restoring the
database](restore-the-database.md).

`kubectl -n jwallet exec deployment/core-reports-feed -- bundle exec bin/reports-feed start-over "The database was restored."`

It first loads the shops whose reports were read in the last day, at normal priority. All others are loaded at low priority.
