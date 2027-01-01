# 0040. All of history in a lake that Spark can ask

Status: accepted (2027-01-01).

## Context

The database that takes payments also keeps every payment there ever was. It is good at one shop's month and at one customer's receipt. Three kinds of
question do not suit it, because they read everything and nobody is waiting for them at a till:

- What did every kind of account hold on 31 March two years ago?
- Of the people who first paid a shop in March, how many came back within 30, 60 or 90 days?
- We built something new. What would it have done with every event since the beginning?

[ClickHouse](0032-reports-from-clickhouse.md) does not have them either: it keeps what shops' own reports need, by shop, and is thrown away and filled again at will.

## Decision

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/lake-dark.svg"><img src="../images/lake-light.svg" width="100%" alt="How all of history gets into the data lake. CockroachDB writes every change into files in SeaweedFS by itself, and from time to time promises that everything up to a moment is there. Spark brings the files into Iceberg tables: only what is new up to that moment, without names or anything a person typed. The figure shows one load. Every table is filled up to the same moment, the new part of the books is added up, and only then one row in the database names a version of each table. Readers go by that row, so they see the whole load or none of it. Once a day every row is compared with the database, and files that still know somebody who left are deleted."></picture>

**Files, not a server.** The lake is nine [Iceberg](https://iceberg.apache.org) tables: accounts, journals, lines, events, orders, payments, refunds, shops
and wallets. They are Parquet files in [SeaweedFS](https://github.com/seaweedfs/seaweedfs), which speaks S3 and runs beside us for free; a real bucket
could take its place. [Spark](https://spark.apache.org) fills them and asks them. Which files belong to which table is noted in CockroachDB, so there is no catalog
server either.

**The database sends its own changes.** A changefeed for each table writes straight into the storage what is committed after the moment it began. What was
there at that moment is read once, in slices, by a few connections that the database serves last. A feed that died is replaced by a new one in the same way, without
working out what was missed.

**One moment for all tables.** From time to time a changefeed promises "everything committed up to this moment is there". A load takes the changes after the last such
moment and up to the newest one that all nine have promised.

**Each table remembers how far it is.** Iceberg saves rows and the moment they go up to in one step. A load that was killed is run again, and
skips the tables that are done. A row that the database sends twice is found by its id. History is saved in pieces of 1 GB, so the first load needs no
more scratch disk for a large table than for a small one, and goes on after the last piece.

**Nobody reads half a load.** When all tables are filled, the new part of the books is added up: every journal has its lines, they cancel out, and
their accounts are known. Only then one row in the database names the version of each table that belongs together, and readers go by that row. A load that does not add up is never
named, and an alert is raised.

**Names never get in.** The changefeed asks only for listed columns, and none of them holds a name, an address or anything a person typed. Of an event only
the fields that its [shape](0026-events-have-fixed-shapes.md) names are kept, and a test fails until somebody has said for each new one whether it is
about a person. What is left are ids.

**Who leaves, leaves here too.** When somebody deletes their account, the next load takes their id and their wallets' ids out of every table. What was paid stays, as it
does in the ledger. Iceberg's old files still have the ids, so they are deleted for good three days later.

**Compared every day.** Every row of the lake is held against the database as it was at that moment (`AS OF SYSTEM TIME`): for each table and day the number of rows,
and a sum over what they say.

**Its logins run out too.** On Kubernetes the lake gets [a database login that lasts an hour](0039-database-logins-that-expire.md), like every service. A
changefeed is started as the lake's role, not as that user, so it goes on when the login ends.

**Nothing waits for it.** No page and no payment reads the lake. When it is off, the only thing missing is the answers to big questions.

## How we know

- `make test-lake` runs against a real database and storage: loads that die at different points, a changefeed that is cancelled, rows
  the database writes again, books that do not balance, a row that is missing, there twice or changed, and somebody who left, looked for in every file by name.
- `make lake-drill` kills the loader, the storage and a changefeed and freezes the database while shops sell and people leave. Then every row is compared.
- `make lake-logins-drill` lets the lake work for two and a half minutes with a real Vault and logins that last 45 seconds.
- Two mistakes were put in on purpose: taking the newest promise of any table instead of the oldest, and not looking for rows that are there already. Both
  were noticed. The second only after the tests were given a table that the database writes again, which none of them did before.
- The tests found real ones too: a lake whose storage had lost its disk could not be started over, because Iceberg wanted to read the lost files first.
- So did the first try with 20 million payments. Changefeeds can send a table's history themselves, and the first version let them. Nine at once used up
  the memory that CockroachDB has for all queries, and a payment would have been refused next. One alone sent 26,000 rows a second. The readers that replaced them send
  188,000, and use almost none of that memory.

How fast and how large it is: [scorecard](../scorecard.md#the-data-lake).

## Where the ideas come from

- Saving rows together with how far one has read is how the [Kafka Connect sink for Iceberg](https://github.com/tabular-io/iceberg-kafka-connect/blob/main/docs/design.md) writes every message once.
- Filling a table where nobody sees it, checking it and then showing it is Netflix's
  [write, audit, publish](https://www.slideshare.net/slideshow/whoops-the-numbers-are-wrong-scaling-data-quality-netflix/77278406). Here the last step shows nine tables at once.
- Iceberg as the one place for a payment company's history is what [Stripe does](https://www.dataengineeringpodcast.com/stripe-trino-iceberg-lakehouse-episode-430), asking it with Trino.

## Not chosen

- **Kafka in between.** Kafka here keeps a week. The files need no reader that must keep up, and the lake can be off for days.
- **Letting the changefeeds send the history.** See above.
- **A nightly copy of the database.** Simple, but it reads everything every night, and the past of an order is lost.
- **MinIO** for the storage. Its free edition is no longer maintained.
- **Spark on many machines.** One process does all of it here. `LAKE_SPARK_MASTER` takes the address of a cluster when it no longer does.
- **ClickHouse reading the lake, or being filled from it.** Then a report would depend on both.

## Consequences

- About 2 GB of memory where it runs, and up to 2.7 during a first load of 94 million ledger lines, so it is off unless asked for (`make lake`, `OVERLAY=kind-lake`).
- Minutes behind, on purpose. Nobody may use it for anything that has to be up to the second.
- A new column has to be added in `tables.py`, and then the lake starts over. An event's new field needs a decision in `events.py`.
- After [restoring the database](../runbooks/restore-the-database.md#the-data-lake) the lake has to start over, or it would remember what never happened. The demo's
  "start over" does it by itself.
- With [several clusters](0025-a-shop-can-change-databases-while-it-sells.md) the lake has only the shops of the one it is attached to. Each cluster needs its own.
- The daily comparison does not look inside events, because the lake keeps less of them on purpose.
