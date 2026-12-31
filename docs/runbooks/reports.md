# Reports

Shops' reports are read from ClickHouse, a copy of the ledger that `core-reports-feed` keeps
([decision 0027](../architecture/0027-reports-from-clickhouse.md)). When the copy is away, late or wrong, reports come
from CockroachDB instead. They are right either way, only slower, so none of this is urgent and no money is involved.

Look first at **Infrastructure** in Grafana, "The reports' copy", and `kubectl -n jwallet logs deployment/core-reports-feed`.

## ReportsCopyBehind

**Means.** Nothing has reached ClickHouse for five minutes. Reports of busy shops take seconds, not milliseconds.

**Confirm.** `SELECT * FROM reports.positions` has the last moment that is in. `SHOW CHANGEFEED JOBS` must list one with
sink `external://journals_topic` that is `running`.

**Do.** The feed goes on by itself when Kafka, ClickHouse and the database are back; nothing is lost while it is
away. A changefeed that was cancelled is made again within ten seconds. One that was paused is not, because somebody meant it:
`RESUME JOB <id>`. `CHANGEFEED` errors in the log: `SET CLUSTER SETTING kv.rangefeed.enabled = true`.

## ReportsCopyDiffers

**Means.** Every shop's copy is compared with the ledger's balances in turn, 200 shops every half minute. For this shop they were not the
same. Its copy was thrown away at once and is being loaded again, and its reports come from CockroachDB meanwhile.

**Confirm.** `reports_feed.differs` in the log names the shop and both figures.

**Do.** Nothing for the shop. Find out why: were rows written to ClickHouse by hand, was the database restored, or does a new
kind of ledger entry count differently in `Reports::Analytics::Rows`? After the third time the feed leaves the shop
to CockroachDB until it is restarted. Never correct rows in ClickHouse by hand.

## ReportsCopyRefused

**Means.** ClickHouse is there but fails or takes more than three seconds, so reports are asked twice.

**Confirm.** `kubectl -n jwallet logs statefulset/clickhouse`. `MEMORY_LIMIT_EXCEEDED` means its limit
(`deploy/clickhouse/small.xml`) is too small for the biggest shop.

**Do.** Raise `max_server_memory_usage` and the pod's limit together. To do without ClickHouse for a while, take
`CLICKHOUSE_URL` off core and restart it.

## Filling it again

Always safe: ClickHouse holds nothing that is not in the ledger. Do it after
[restoring the database](restore-the-database.md).

`kubectl -n jwallet exec deployment/core-reports-feed -- bundle exec bin/reports-feed start-over "The database was restored."`

It loads the shops whose reports were read in the last day first, at the usual priority. All others wait for a quiet database.
