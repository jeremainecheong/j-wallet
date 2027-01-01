# 0032. Real-time reports in ClickHouse

Status: accepted (2026-12-31). Revises one point of [0022](0022-reports-are-sums-of-the-ledger.md), which rejected a reporting
database.

## Context

Stored daily totals made reports fast for almost every shop. For the largest shop in the [large
dataset](../scorecard.md#large-datasets) they were not enough: eight concurrent requests for its monthly report took 3.2 seconds,
because the current hour and part of the previous month are aggregated on request, by the same database that processes payments.

CockroachDB stores data by row and replicates it safely. ClickHouse stores data by column, which suits aggregating a million rows.
0022 rejected such a database mainly because its figures would lag behind the sale the owner is looking at. So the condition for
using one was that reports stay up to date.

## Decision

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/exact-dark.svg"><img src="../images/exact-light.svg" width="100%" alt="How a ClickHouse report stays exact although ClickHouse is seconds behind. Core commits sales to CockroachDB. A changefeed sends the ID of every journal to Kafka, with resolved timestamps that mark everything up to that time as sent. The reports feed reads those journals from the ledger, writes them to ClickHouse and records the timestamp. A report reads everything up to that timestamp from ClickHouse and the remaining seconds from the ledger, so every sale is counted exactly once. An audit compares each shop's rows with its ledger balances. If ClickHouse is unavailable, reports use the stored days in CockroachDB."></picture>

**One timestamp divides the query.** CockroachDB records the commit time of each row, and a changefeed periodically emits a
resolved timestamp, which guarantees that everything up to that time has been sent. A report reads rows committed up to that
timestamp from ClickHouse, and later rows from the ledger. Every journal is on exactly one side. So a report includes a sale made
a second ago, even if ClickHouse has not received it yet, and never counts a sale twice.

**Messages contain only journal ids.** A changefeed on `ledger.journals` sends ids to Kafka. `core-reports-feed` reads those
journals from the ledger, with the same SQL that computes the stored days, and writes the result to ClickHouse. Duplicate, late or
out-of-order messages are therefore harmless: the same row is written again, and rows with the same key count once.

**Rows are written before the position.** The feed's position is stored in CockroachDB, not in Kafka, and is written after
ClickHouse has the rows on disk. After a crash in between, the work is repeated.

**Continuous audit.** `Audit` goes through the shops in turn and compares the ClickHouse totals with the ledger balances at the
same timestamp. A shop that differs by a cent is taken out of use, cleared and reloaded. A statement whose totals do not match is
not shown but computed from the ledger instead.

**Fallback.** When ClickHouse is down, slow (3 seconds), more than two minutes behind, or has not loaded the shop yet, reports use
the stored days as before. After a failure core skips ClickHouse for five seconds. Payments do not depend on any of this.

**It can be rebuilt at any time.** Each rebuild uses its own set of tables. If messages or tables are lost, or a new version
computes rows differently, the feed creates new tables and loads every shop from a snapshot of the ledger (`AS OF SYSTEM TIME`).
Shops whose reports were read in the last day are loaded first, at normal priority. The others are loaded at low priority.

## Verification

- Every example in `reports_spec.rb` runs every kind of query on both databases, and the results must be identical.
- `make reports-drill` kills the feed, ClickHouse and Kafka, cancels the changefeed and drops the tables while customers pay. A
  checker records which sales were confirmed before each report was requested and which had started by the time it was returned.
  The report must include all of the former and nothing beyond the latter.
- Three faults were injected: omitting the last seconds, ignoring the dividing timestamp, and a feed that drops one journal in
  ten. The checker detected each of them.
- The first run of the drill found a real fault: a shop under repair could be reloaded before its old rows were deleted, so the
  new rows were deleted with them.

The measured improvement is in the [scorecard](../scorecard.md#reports-from-clickhouse).

## Sources

Combining a complete but delayed part with a recent one at query time is Nathan Marz's [lambda
architecture](https://en.wikipedia.org/wiki/Lambda_architecture). Jay Kreps [described its main
weakness](https://www.oreilly.com/radar/questioning-the-lambda-architecture/): two implementations that must agree. Here both
parts use the same SQL over the same ledger. The dividing timestamp is CockroachDB's [resolved
timestamp](https://www.cockroachlabs.com/docs/v26.1/changefeed-messages).

## Not chosen

- **Using the existing events.** They are meant for shops and customers. Some journals have no event, and an event does not say
  which of a shop's balances changed.
- **ClickHouse reading Kafka directly.** It stores the message contents, and ours contain only a journal id. We would also have to
  determine from ClickHouse up to which timestamp it is complete, which exact reports depend on.
- **Only ClickHouse, a few seconds behind.** Simpler, but a report would miss the sale just made.
- **Removing the stored days.** They are the fallback when ClickHouse is unavailable, and an independent check of every figure.

## Consequences

- One more server to run: about 110 MB of memory when idle, at most 1.5 GB.
- A migration that writes to all rows of `ledger.postings` gives them a new time of commit. Run `reports-feed start-over` after one, and after
  [restoring the database](../runbooks/restore-the-database.md#the-reports-copy).
- A shop hosted on another cluster gets its reports from the stored days, because copied journals keep their original timestamps.
- One feed is enough. Running two is harmless: both write the same rows, and the position never moves backwards.
- There is no gain for a year of completed days, which were already aggregated. The gain is in the most recent hours of a busy
  shop.
- Raise `Analytics::VERSION` when the meaning of a row changes. Each version uses separate tables, so a release can be rolled
  back.
- [Shadow testing](0031-a-new-version-must-give-the-same-answers.md) compares reports from the stored days only, because its
  copies of the database have no ClickHouse. Reports from ClickHouse are checked by `make reports-drill` and by the feed's own
  audit every 30 seconds.
