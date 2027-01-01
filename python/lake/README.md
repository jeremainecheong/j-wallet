# lake

All of history, in files that [Spark](https://spark.apache.org) can ask anything: every ledger line, order, payment, refund and event since the beginning, as
[Iceberg](https://iceberg.apache.org) tables. Why it exists and how it stays right: [decision 0040](../../docs/architecture/0040-a-lake-for-all-of-history.md). When it does
not: [runbook](../../docs/runbooks/lake.md).

```sh
make lake          # beside a running stack or demo; about 2 GB of memory
make lake-down     # takes it away again, with its files
make test-lake     # against a real database and storage of its own
make lake-drill    # kills everything while shops sell, then compares every row
make lake-logins-drill   # database logins from Vault that end after 45 seconds
```

## Asking

```sh
lake() { docker exec jwallet-lake-1 jwallet-lake "$@"; }

lake books --on 2026-12-31                     # what every kind of account held at the end of that day
lake regulars                                  # month by month, how many new customers came back within 30, 60 and 90 days
lake sql "SELECT method, count(*), sum(amount) FROM payments WHERE status = 'SUCCEEDED' GROUP BY method"
lake check                                     # every row against the database, as of the same moment
```

Amounts are in cents. The tables are `accounts`, `journals`, `lines`, `events`, `orders`, `payments`, `refunds`, `shops` and `wallets`; their columns are in
[`tables.py`](src/jwallet_lake/tables.py). All of them are as of one moment, that of the last finished load (every five minutes, `LAKE_LOAD_EVERY`).

## Sending the past again

Something new may want to have seen every event there ever was. Kafka forgets, the lake does not:

```sh
lake replay --from 2026-01-01 --to 2027-01-01 --type payment.succeeded --topic replay.jwallet.payments.v1
```

The messages look like the live ones, without the few fields that hold names or text, and in the order they were made. A live topic (`jwallet.*`) is refused, or every
customer would get last year's emails again.

## What is where

| File | What is there |
| --- | --- |
| `tables.py` | What is kept, column by column. Nothing else leaves the database |
| `events.py` | Which fields of an event may stay, and which are ids of people |
| `feeds.py`, `landing.py` | The changefeeds, and the files they write |
| `history.py` | Reads what a table had before its changefeed began |
| `load.py` | A load. Start here |
| `login.py` | The database login from Vault, on Kubernetes |
| `store.py` | What is noted in CockroachDB: who is loading, and which versions of the tables belong together |
| `forget.py`, `tidy.py` | Takes out who left; makes large files of small ones and deletes old ones |
| `audit.py` | The comparison with the database |
| `asks.py`, `replay.py` | The questions above |
| `follow.py` | The service: a load every few minutes, once a day the rest, and figures for Prometheus |

It is a project of its own beside `python/packages`, because Spark's Python runs on 3.12 here and the rest on 3.14. The tests also need Java 17 or 21 on the machine; Spark 4.1 does not start on the newest ones. `bin/jars` fetches the Java parts, each checked
against the sum in `jars.txt`.

## Settings

| | |
| --- | --- |
| `LAKE_DATABASE_URL`, `LAKE_STORAGE_URL` | Where both are. `LAKE_STORAGE_URL_FOR_DATABASE` when the database reaches the storage by another name |
| `LAKE_ACCESS_KEY`, `LAKE_SECRET_KEY`, `LAKE_BUCKET`, `LAKE_REGION` | The storage's. A real S3 bucket works the same |
| `LAKE_LOAD_EVERY` | Seconds between loads (300) |
| `LAKE_KEEP_OLD_FILES_DAYS` | How long an old version of a table can still be read, and how long the id of somebody who left can still be in an old file (3) |
| `LAKE_MEMORY` | For Spark (1g) |
| `LAKE_SPARK_MASTER` | `local[4]`: four tasks at once. More of them need more `LAKE_MEMORY`. Or the address of a Spark cluster |

## A new column or event field

1. A column: add it in `tables.py`, release, then `jwallet-lake start-over`. If it is the id of a person, name it in `people`.
2. A field of an event: `uv run pytest` fails until `events.py` says whether it may stay.
