# 0040. Data lake with Spark and Iceberg

Status: accepted (2027-01-01).

## Context

The payment database also stores the complete payment history. It handles queries for one shop's month or one customer's receipt
well. Three kinds of query do not suit it, because they scan all data and are not time-critical:

- What was the balance of every account type on 31 March two years ago?
- Of the customers who first paid a shop in March, how many returned within 30, 60 or 90 days?
- What would a new feature have done with every event in the history?

[ClickHouse](0032-reports-from-clickhouse.md) is not suitable either: it stores only what the shops' reports need, by shop, and
can be dropped and rebuilt at any time.

## Decision

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/lake-dark.svg"><img src="../images/lake-light.svg" width="100%" alt="How the data lake is loaded. CockroachDB changefeeds write every change to files in SeaweedFS, with resolved timestamps that mark the data as complete up to that time. Spark loads the new rows up to that timestamp into Iceberg tables, without names or other personal text. Each load brings every table up to the same timestamp, checks that the new ledger entries balance, and then publishes the version of each table in one database row. Readers use that row, so a load is visible in full or not at all. Once a day every row is compared with the database, and files holding deleted customers' data are removed."></picture>

**Storage.** The lake is nine [Iceberg](https://iceberg.apache.org) tables: accounts, journals, lines, events, orders, payments,
refunds, shops and wallets. They are Parquet files in [SeaweedFS](https://github.com/seaweedfs/seaweedfs), which has an
S3-compatible API and is self-hosted for free; a real S3 bucket could replace it. [Spark](https://spark.apache.org) loads and
queries them. The Iceberg catalog is stored in CockroachDB, so no catalog server is needed.

**Change data capture.** A changefeed for each table writes every change committed after its start directly to the storage. The
data that existed at that time is read once, in slices, by a few low-priority connections. A failed changefeed is replaced by a
new one in the same way, without having to determine what was missed.

**One timestamp for all tables.** Each changefeed periodically emits a resolved timestamp, which guarantees that all changes up to
it have been written. A load reads the changes after the previous timestamp and up to the newest one that all nine tables have
reached.

**Each table stores its own position.** Iceberg commits rows and their timestamp atomically. A load that was killed is repeated
and skips the tables that are complete. Rows that are sent twice are deduplicated by id. History is loaded in chunks of 1 GB, so
the first load needs no more temporary disk space for a large table than for a small one, and resumes after the last chunk.

**Atomic publishing.** When all tables are loaded, the new journals are validated: every journal has its lines, they sum to zero,
and their accounts exist. Only then is one row in the database updated with the matching version of each table, and readers use
the versions in that row. A load that fails validation is never published, and an alert fires.

**No names or free text are stored.** The changefeed selects only listed columns, and none of them contains a name, an address or
text typed by a person. Only event fields defined in the [schema](0026-events-have-fixed-shapes.md) are kept, and a test fails
until each new field is classified as personal or not. The only personal data left is ids.

**Account deletion applies to the lake.** When a customer deletes their account, the next load removes their id and their wallets'
ids from every table. The payments stay, as in the ledger. Iceberg's old files still contain the ids, so they are permanently
deleted three days later.

**Daily comparison.** Every row of the lake is compared with the database at the same timestamp (`AS OF SYSTEM TIME`): the number
of rows and a checksum over their contents, for each table and day.

**Expiring credentials.** On Kubernetes the lake gets [a database login that lasts an hour](0039-database-logins-that-expire.md),
like every service. A changefeed is owned by the lake's role, not by that user, so it continues when the login expires.

**No dependencies.** No page and no payment reads the lake. When it is down, only analytical queries are affected.

## Verification

- `make test-lake` runs against a real database and storage: loads that crash at different points, a cancelled changefeed, rows
  that are sent again, an unbalanced ledger, a missing, duplicated or changed row, and a deleted customer, whose id is searched
  for in every file.
- `make lake-drill` kills the loader, the storage and a changefeed and freezes the database during sales and account deletions.
  Then every row is compared.
- `make lake-logins-drill` runs the lake for two and a half minutes with a real Vault and credentials that last 45 seconds.
- Two faults were injected: using the newest resolved timestamp of any table instead of the oldest, and skipping deduplication.
  Both were detected, the second only after a test with resent rows was added.
- The tests also found a real fault: a lake whose storage had lost its disk could not be rebuilt, because Iceberg tried to read
  the lost files first.
- The first run with 20 million payments found another. Changefeeds can send a table's existing rows themselves, and the first
  version used this. Nine at once used up CockroachDB's query memory, and payments would have started to fail. One alone sent
  26,000 rows a second. The readers that replaced them send 188,000 and use almost none of that memory.

Speed and size: [scorecard](../scorecard.md#the-data-lake).

## Sources

- Committing rows and the read position together is how the [Kafka Connect sink for
  Iceberg](https://github.com/tabular-io/iceberg-kafka-connect/blob/main/docs/design.md) achieves exactly-once writes.
- Loading data without publishing it, validating it and then publishing it is Netflix's [write, audit,
  publish](https://www.slideshare.net/slideshow/whoops-the-numbers-are-wrong-scaling-data-quality-netflix/77278406). Here the last
  step publishes nine tables at once.
- Using Iceberg for a payment company's history is what [Stripe
  does](https://www.dataengineeringpodcast.com/stripe-trino-iceberg-lakehouse-episode-430), with Trino as the query engine.

## Not chosen

- **Kafka in between.** Kafka here retains a week of data. Files need no consumer that keeps up, so the lake can be off for days.
- **Initial load through the changefeeds.** See above.
- **A nightly copy of the database.** Simple, but it reads everything every night, and the change history of an order is lost.
- **MinIO** for the storage. Its free edition is no longer maintained.
- **A Spark cluster.** One process is enough here. `LAKE_SPARK_MASTER` accepts the address of a cluster if that changes.
- **ClickHouse reading from the lake.** Then a report would depend on both.

## Consequences

- About 2 GB of memory where it runs, and up to 2.7 during a first load of 94 million ledger lines, so it is off unless asked for (`make lake`, `OVERLAY=kind-lake`).
- The data is minutes behind by design. It must not be used where up-to-date data is required.
- A new column has to be added in `tables.py`, and then the lake is rebuilt. A new event field has to be classified in
  `events.py`.
- After [restoring the database](../runbooks/restore-the-database.md#the-data-lake) the lake has to be rebuilt, because it would
  contain changes that no longer exist in the database. The demo's "start over" does this automatically.
- With [several clusters](0025-a-shop-can-change-databases-while-it-sells.md) the lake contains only the shops of the cluster it
  is attached to. Each cluster needs its own.
- The daily comparison does not cover event contents, because the lake intentionally stores fewer fields.
