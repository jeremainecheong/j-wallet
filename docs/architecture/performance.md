# <picture><source media="(prefers-color-scheme: dark)" srcset="../images/icons/trendingup-dark.svg"><img src="../images/icons/trendingup-light.svg" width="26" alt=""></picture> Performance

How jwallet handles busy shops, traffic peaks and large ledgers. All figures were measured on one 4-core machine that also generated
the load. The [scorecard](../scorecard.md) has every result, including missed targets.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/speed-dark.svg"><img src="../images/speed-light.svg" width="100%" alt="The slowest 1 in 100 requests against its target, in milliseconds. A shop&#x27;s balance: 27 of 90, A shop creates an order: 48 of 160, Opening a checkout: 50 of 120, Ringing up a sale at the till: 108 of 200, The wallet&#x27;s home screen: 108 of 250, Sending money: 151 of 300, Paying from the wallet: 178 of 350, Paying out instantly: 226 of 600, Paying at the till: 288 of 500"></picture>

## Sharded balances

Every payment updates the shop's pending balance and our fees. With one row per balance, all payments would wait for the same row lock.
These balances are therefore split over several rows.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/shards-dark.svg"><img src="../images/shards-light.svg" width="100%" alt="Hot accounts. Before, every payment to one busy shop waited for the same balance row, so they went one at a time: 60 payments a second. Now an account that has no lower limit, such as our fees or a shop&#x27;s pending money, is spread over 16 rows; a payment adds to one of them at random, and the balance is the sum: 94 payments a second. Accounts that may not go below zero, such as a wallet, keep one row, locked while it is checked."></picture>

| Account | Rows | Why |
| --- | --- | --- |
| Our fees, a shop's pending balance | 16, chosen at random | They have no lower limit, so no check is needed and payments do not wait for each other |
| Wallets, a shop's available, held and reserved balances | 1, locked in ID order | They must not go below zero, so the exact balance is checked first |

A balance is `ledger.balances.amount` plus its 16 shards. [recon](../../python/packages/jwallet_recon/README.md) compares every
balance with its postings each hour. Code: [`Ledger::Book`](../../ruby/core/packs/ledger), migration
[`0160`](../../db/migrations/0160_balance_shards.sql).

## Group commit

Payments that are waiting at the same time are committed in one transaction. Each keeps its own journal, event and response. A payment that arrives
alone is committed immediately. Groups only form while earlier payments are being committed.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/together-dark.svg"><img src="../images/together-light.svg" width="100%" alt="Group commit. Before, each payment made 18 trips to the database and a commit of its own: 108 a second at most. Now whoever finds a lane free takes everybody who is waiting, and pays them all in one SERIALIZABLE transaction with 7 trips: 754 a second. A payment on its own waits for nobody. Somebody whose wallet the other lane is busy with waits for the next group. Each payment keeps a journal, an event and a key of its own."></picture>

| Payments for existing orders | Before | After |
| --- | --- | --- |
| Peak on one machine, three alternating rounds | 95 to 128 a second | 723 to 929 a second |
| 32 continuous clients | 126 a second, median 225 ms | 297 a second, median 105 ms |
| Including order creation, all at one shop | 79 a second | 241 a second |
| One client | unchanged | unchanged |

```sh
jwallet-loadgen run --scenarios ready-orders --threads 300 --target 127.0.0.1:50051,127.0.0.1:50052   # two copies of core
```

- **Flat combining.** The first thread to find a free lane commits all waiting payments
  ([paper](https://people.csail.mit.edu/shanir/publications/Flat%20Combining%20SPAA%2010.pdf) by Danny Hendler, Itai Incze, Nir Shavit and Moran Tzafrir).
- **Adaptive group size.** As in TCP congestion control, groups grow while commits are fast and shrink when they slow down.
- **Independent lanes.** If another lane is using a wallet, payments from that wallet wait for the next group and do not block the database.
- **Fewer round trips.** Locks and lookups are batched. A whole group needs 7 round trips, where a single payment used to need 18.
- **Fewer index entries.** We removed nine per payment, including redundant ones. Ledger lines are
  stored next to their journal, which saves a lookup.
- **Cached query plans.** CockroachDB used to plan every statement again, because each contained new IDs. `core` now sends IDs, times and JSON
  as parameters ([`Remembered`](../../ruby/gems/jwallet-shared/lib/jwallet/shared/remembered.rb) for groups,
  [`PlannedOnce`](../../ruby/gems/jwallet-shared/lib/jwallet/shared/planned_once.rb) for every other query). Statuses stay in the SQL text, because they
  determine which partial index can be used. Together with the lighter payment, this gave about 12% more requests over HTTP.
- **Time-ordered IDs.** New rows go to sixteen ranges of a table instead of random positions among a hundred million rows, so inserts rarely read from
  disk ([`Ids.fresh`](../../ruby/gems/jwallet-shared/lib/jwallet/shared/ids.rb), after UUIDv7).
- **Lighter fraud check.** [Profiling](0034-we-can-see-which-code-is-busy.md) showed that it took more than half of `core`'s work for a payment.
  Reading less data gave 15% more payments, measured in rounds alternating with the previous version.

The target was 10 times the original throughput, and we reached 7 with a small ledger. With 102 million ledger lines and the customers in them, one machine handles about
447 payments a second. [Decision 0024](0024-payments-that-arrive-together-share-a-transaction.md) covers the limits
and trade-offs.

## Load shedding

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/overload-dark.svg"><img src="../images/overload-light.svg" width="100%" alt="Overload. As requests queue at edge_api it turns away the least important first: browsing from 35 percent full, opening a checkout from 70 percent, and payments only when it is full. Those turned away get a 503 that says when to come back. Behind it, core&#x27;s 256 threads, a fifth of them kept for paying, queue for 16 database connections for at most 4 seconds, and fraud checks have 8 connections of their own. At 200 requests a second, twice as many payments are answered as before."></picture>

- **Priorities.** [`edge_api`](../../ruby/edge_api/app/lib/overload.rb) rejects browsing when its queue is 35% full, new checkouts at 70%, and
  payments only when it is full. At 200 requests a second, this raised the share of answered payments from 52% to all of them.
- **Retries.** Rejected requests get a `503` with `Retry-After`, and the website retries automatically.
- **Connection queue.** `core` accepts 256 concurrent calls over 16 database connections. Compared with 32 threads, this raised throughput from
  83 to 142 payments a second, because a short wait for a connection costs less than more transaction conflicts.
- **Reserved capacity.** Lists and reports can use up to 80% of `core`'s threads, and the rest is kept for payments. Above that they are rejected, and are
  let back in gradually over 3 seconds. [`Reserve`](../../ruby/core/lib/jwallet/core/reserve.rb) follows the load shedder in Stripe's
  [Scaling your API with rate limiters](https://stripe.com/blog/rate-limiters) (Paul Tarjan). Like theirs, it fails open and has an observe-only mode
  (`CORE_RESERVE=observe`). Theirs covers a whole fleet. Ours covers the threads of one process, so it
  needs no shared state.
- **Isolated fraud checks.** They have 8 dedicated connections, a 150 ms timeout and a circuit breaker that opens after 5 failures. They add about 9 ms.

## Transaction contention

| Technique | Effect |
| --- | --- |
| `SERIALIZABLE` isolation | Results are the same as if payments ran one after another. Conflicts (`40001`) are retried up to 5 times with random delays |
| Fixed lock order | Order, shop, wallets, balances, then by ID, which prevents deadlocks |
| Single write statement | One CTE writes the journals, postings and balance changes of a group, which takes one round trip and keeps locks short |
| No network calls | Calls to Stripe run in a [workflow](life-of-a-payment.md), never inside a transaction |

## Reports

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/exact-dark.svg"><img src="../images/exact-light.svg" width="100%" alt="How a report from ClickHouse is exact although ClickHouse is seconds behind. Core commits sales to CockroachDB. A changefeed sends the id of every journal to Kafka, and from time to time says that everything up to a moment has been sent. The reports feed reads what those journals did from the ledger, writes it to ClickHouse, and then notes the moment. A report takes everything committed up to that moment from ClickHouse, and the seconds after it from the ledger, so no sale is missing and none counts twice. An audit compares each shop&#x27;s rows with the ledger&#x27;s balances, and the stored days in CockroachDB answer when ClickHouse cannot."></picture>

Shop reports are calculated in ClickHouse, a column-oriented analytics database. Its copy of the ledger is a few seconds behind, so
newer entries are read from the ledger itself. Reports therefore include sales from a second ago.

| Monthly report for a shop with 1.5 million sales, compared with the previous month | Stored daily totals | ClickHouse |
| --- | --- | --- |
| One client | 244 ms | 80 ms |
| 8 concurrent clients | 790 ms | 390 ms |
| One client, after 8,100 sales in the last hour | 941 ms | 157 ms |
| Two-year report, one client, after an ordinary hour | 304 ms | 363 ms |

ClickHouse helps most while a shop is busy, because totalling the last hour was the slow part. Completed days were already fast,
so reports over a year or more are no faster. All figures: [scorecard](../scorecard.md#reports-from-clickhouse).

[Decision 0032](0032-reports-from-clickhouse.md) covers accuracy and failure handling.

If ClickHouse is unavailable, reports fall back to daily totals in CockroachDB:

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/rollup-dark.svg"><img src="../images/rollup-light.svg" width="100%" alt="How reports stay fast and right. Every figure is a sum of ledger postings. Fifteen minutes after a day ends on the shop&#x27;s own clock, a schedule adds it up once and stores it by hour, item and account. Opening a report joins the stored days with today, added up at that moment by the same SQL. An hourly check compares stored days with the ledger."></picture>

Completed days are totalled once and stored. Completed hours of the current day are stored on first use, and only the last hour is calculated on request. We [rejected](0022-reports-are-sums-of-the-ledger.md)
per-payment counters, because all payments to a shop would wait for one row again.

## Free-threaded Python

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/threads-dark.svg"><img src="../images/threads-light.svg" width="100%" alt="Reconciliation in free-threaded Python. Core leaves a job as a row, recon claims it, reads our books as a read-only user and Stripe&#x27;s lists at five requests a second, and compares them in several threads. Comparing 400,000 items takes 1.73 seconds with one thread and 0.71 with eight, 2.4 times faster. With the usual global lock more threads do not help: 2.12 seconds with one, 2.07 with eight."></picture>

`recon` reconciles the ledger with Stripe. It uses the free-threaded build of Python, which has no global interpreter lock (GIL) and can use all processor
cores. Comparing 400,000 items takes 0.7 s, 2.4 times faster than on one thread. A test fails if any library re-enables the GIL ([0003](0003-python-is-read-only-for-money.md)).

## Large datasets

`jwallet-loadgen history` generates 2.2 million customers, 20,000 shops, 44 million payments and 202 million ledger lines.

| 8 concurrent clients | Median | 99th percentile |
| --- | --- | --- |
| Wallet payment | 112 ms | 211 ms |
| Wallet home screen | 73 ms | 112 ms |
| Sales list of the largest shop, with 2.2 million sales | 48 ms | 80 ms |
| Verifying every balance and journal | 6 min 47 s in total | |

Techniques:

- **Query checks.** `make check-queries` plans every query as if each table had 20 million rows, and fails on full table
  scans.
- **Prefix compression.** A ledger line's ID is its journal's ID plus a line number. The database compresses shared prefixes,
  so the ledger needs 28% less disk.
- **Separate reads and writes.** Large reads inside a transaction cause retries. The report job therefore
  reads a recent snapshot outside a transaction and saves in a short one. Only one worker handles a shop at a time.
- **Short-term caching.** Figures for very large shops are cached for a minute. While one request refreshes them, others get the previous values.
- **Paged background jobs.** Sweeps have a time limit and resume where they stopped.
- **Known gaps.** Some pages of the largest shop, such as its payout list, still miss their targets. Its monthly report was the slowest page until
  it moved to [ClickHouse](#reports). See the [scorecard](../scorecard.md) for every page.

The full history is also stored in a [data lake](0040-a-lake-for-all-of-history.md). 174 million rows from 20 million payments were loaded within 23 minutes. A full comparison with the database found 0 differences.

## Caching

| Data | Location | Lifetime |
| --- | --- | --- |
| API key lookups | Redis | 60 s |
| Customer session revocations | Redis | 15 s |
| Rate limits by key, address and email | Redis | rate limit window |
| Photos | Browser | one year, with versioned file names |
| App shell | Service worker | until the next version. Balances and personal pages are never cached |

## Latency breakdown

A continuous profiler samples each Ruby service and the database 19 times a second
([0034](0034-we-can-see-which-code-is-busy.md)). Run `make observe` and open Processor time in Grafana.

```sh
make profile                                                       # every service, and the database by statement
make profile ARGS="--service core --under OrdersService#pay_with_wallet"    # one call, line by line
```

## Reproducing the measurements

| Command | Measures |
| --- | --- |
| `make perf` | Latency of every user journey against its target |
| `make ramp` | Maximum load, and behaviour beyond it |
| `make soak` | 30 minutes of everyday traffic: 53,655 requests, none failed |
| `make check-queries` | Full table scans |
| `make profile` | Processor time by code and query |
