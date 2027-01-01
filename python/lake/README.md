# lake

The data lake: every ledger line, order, payment, refund and event since the beginning, as [Iceberg](https://iceberg.apache.org)
tables that [Spark](https://spark.apache.org) can query. Design and consistency: [decision
0040](../../docs/architecture/0040-a-lake-for-all-of-history.md). Troubleshooting: [runbook](../../docs/runbooks/lake.md).

```sh
make lake          # beside a running stack or demo; about 2 GB of memory
make lake-down     # removes it and its files
make test-lake     # against a real database and storage of its own
make lake-drill    # kills each part during sales, then compares every row
make lake-logins-drill   # database credentials from Vault that expire after 45 seconds
```

## Queries

```sh
lake() { docker exec jwallet-lake-1 jwallet-lake "$@"; }

lake books --on 2026-12-31                     # balance of every kind of account at the end of that day
lake regulars                                  # by month, how many new customers returned within 30, 60 and 90 days
lake sql "SELECT method, count(*), sum(amount) FROM payments WHERE status = 'SUCCEEDED' GROUP BY method"
lake check                                     # compares every row with the database at the same point in time
```

Amounts are in cents. The tables are `accounts`, `journals`, `lines`, `events`, `orders`, `payments`, `refunds`, `shops` and
`wallets`; their columns are in [`tables.py`](src/jwallet_lake/tables.py). All of them show the same point in time, that of the
last finished load (every five minutes, `LAKE_LOAD_EVERY`).

## Replaying events

A new consumer may need every past event. Kafka deletes old events, the lake keeps them:

```sh
lake replay --from 2026-01-01 --to 2027-01-01 --type payment.succeeded --topic replay.jwallet.payments.v1
```

The messages have the same format as the live ones, without the few fields that hold names or text, in their original order. A
live topic (`jwallet.*`) is refused, because customers would otherwise receive last year's emails again.

## Files

| File | Contents |
| --- | --- |
| `tables.py` | The stored columns. Nothing else leaves the database |
| `events.py` | Which event fields are stored, and which are ids of people |
| `feeds.py`, `landing.py` | The changefeeds, and the files they write |
| `history.py` | Reads the rows from before the changefeed began |
| `load.py` | A load. Start here |
| `login.py` | The database login from Vault, on Kubernetes |
| `store.py` | State in CockroachDB: which process is loading, and which table versions belong together |
| `forget.py`, `tidy.py` | Removes the data of deleted customers; merges small files and deletes old ones |
| `audit.py` | The comparison with the database |
| `asks.py`, `replay.py` | The queries and the replay above |
| `follow.py` | The service: a load every few minutes, daily maintenance, and metrics for Prometheus |

It is a separate project from `python/packages`, because Spark's Python runs on 3.12 here and the other packages on 3.14. The
tests also need Java 17 or 21; Spark 4.1 does not start on the newest versions. `bin/jars` downloads the Java libraries and
verifies each against its checksum in `jars.txt`.

## Settings

| | |
| --- | --- |
| `LAKE_DATABASE_URL`, `LAKE_STORAGE_URL` | Addresses of the database and the storage. Set `LAKE_STORAGE_URL_FOR_DATABASE` when the database reaches the storage under another name |
| `LAKE_ACCESS_KEY`, `LAKE_SECRET_KEY`, `LAKE_BUCKET`, `LAKE_REGION` | Storage credentials. A real S3 bucket works the same way |
| `LAKE_LOAD_EVERY` | Seconds between loads (300) |
| `LAKE_KEEP_OLD_FILES_DAYS` | How many days an old table version stays readable, and how long the id of a deleted customer can remain in an old file (3) |
| `LAKE_MEMORY` | Memory for Spark (1g) |
| `LAKE_SPARK_MASTER` | `local[4]`, four tasks at once (more tasks need more `LAKE_MEMORY`), or the address of a Spark cluster |

## A new column or event field

1. A column: add it in `tables.py`, release, then run `jwallet-lake start-over`. If it is the id of a person, list it in `people`.
2. An event field: `uv run pytest` fails until `events.py` says whether it is stored.
