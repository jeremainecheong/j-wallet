# <picture><source media="(prefers-color-scheme: dark)" srcset="../images/icons/trendingup-dark.svg"><img src="../images/icons/trendingup-light.svg" width="26" alt=""></picture> Speed and scale

How jwallet stays quick when one shop is busy, when everybody comes at once, and when there are years of business in the
books. All figures are from one 4-core machine that also ran the load, and are repeatable; the [scorecard](../scorecard.md) has the
rest, including what missed its target.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/speed-dark.svg"><img src="../images/speed-light.svg" width="100%" alt="The slowest 1 in 100 requests against its target, in milliseconds. A shop&#x27;s balance: 27 of 90, A shop creates an order: 48 of 160, Opening a checkout: 50 of 120, Ringing up a sale at the till: 108 of 200, The wallet&#x27;s home screen: 108 of 250, Sending money: 151 of 300, Paying from the wallet: 178 of 350, Paying out instantly: 226 of 600, Paying at the till: 288 of 500"></picture>

## Sharded balances: a busy shop is not one long queue

Every payment adds to the shop's pending money and to our fees. As one row each, those would make all payments wait for one another,
because a database lets one transaction at a time change a row.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/shards-dark.svg"><img src="../images/shards-light.svg" width="100%" alt="Hot accounts. Before, every payment to one busy shop waited for the same balance row, so they went one at a time: 60 payments a second. Now an account that has no lower limit, such as our fees or a shop&#x27;s pending money, is spread over 16 rows; a payment adds to one of them at random, and the balance is the sum: 94 payments a second. Accounts that may not go below zero, such as a wallet, keep one row, locked while it is checked."></picture>

| Account | Rows | Why |
| --- | --- | --- |
| Our fees, a shop's pending money | 16, one picked at random | Nothing has to be checked before adding, so payments need not see each other |
| A wallet, a shop's available, held and reserved money | 1, locked in id order | It may never go below zero, so whoever takes money out has to know exactly what is there |

Reading a balance adds `ledger.balances.amount` to the 16 shards. The code is
[`Ledger::Book`](../../ruby/core/packs/ledger), the table came with migration
[`0160`](../../db/migrations/0160_balance_shards.sql), and [recon](../../python/packages/jwallet_recon/README.md) compares every
balance with its postings each hour.

## Payments that arrive together share a transaction

Payments that wait at the same moment are paid in one transaction, and each still gets a journal, an event and an answer of its own. Nobody waits
for a group to fill: one payment on its own goes at once, and groups grow only while others are at work.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/together-dark.svg"><img src="../images/together-light.svg" width="100%" alt="Group commit. Before, each payment made 18 trips to the database and a commit of its own: 108 a second at most. Now whoever finds a lane free takes everybody who is waiting, and pays them all in one SERIALIZABLE transaction with 7 trips: 754 a second. A payment on its own waits for nobody. Somebody whose wallet the other lane is busy with waits for the next group. Each payment keeps a journal, an event and a key of its own."></picture>

| Paying for orders that are ready | Before | Now |
| --- | --- | --- |
| The most one machine takes, three rounds taking turns | 95 to 128 a second | 723 to 929 a second |
| 32 people paying without a pause | 126 a second, median 225 ms | 297 a second, median 105 ms |
| Making the order as well, all at one shop | 79 a second | 241 a second |
| One person at a time | the same | the same |

```sh
jwallet-loadgen run --scenarios ready-orders --threads 300 --target 127.0.0.1:50051,127.0.0.1:50052   # two copies of core
```

- **Whoever finds a lane free works for everybody waiting.** This is
  [flat combining](https://people.csail.mit.edu/shanir/publications/Flat%20Combining%20SPAA%2010.pdf), by Danny Hendler, Itai Incze, Nir Shavit and Moran Tzafrir.
- **The size of a group is found out**, the way TCP finds out how much a network carries: larger while it stays quick, smaller when it does not.
- **Lanes keep out of each other's way.** A payment from a wallet the other lane is busy with waits for the next group instead of in the database.
- **One trip for many reads.** All of a group's locks and lookups go to the database in one message: 7 trips for a group where one payment took 18.
- **Fewer copies of a payment.** Nine index entries went, among them ones that only repeated what a stricter index already said. A ledger line is
  now kept beside its journal, so finding it takes no second lookup.
- **Planned once.** CockroachDB planned every statement again, because the ids in it were new. Now core sends ids, times and JSON
  beside the text ([`Remembered`](../../ruby/gems/jwallet-shared/lib/jwallet/shared/remembered.rb) for groups,
  [`PlannedOnce`](../../ruby/gems/jwallet-shared/lib/jwallet/shared/planned_once.rb) for every other query). Statuses stay in the text, because they
  decide which partial index can be used. Over HTTP this and the lighter payment let one machine finish about 12% more requests.

- **Ids that stay together.** New rows stand in sixteen places of a table instead of anywhere among a hundred million, so the database rarely has to go to
  disk to add one ([`Ids.fresh`](../../ruby/gems/jwallet-shared/lib/jwallet/shared/ids.rb), after UUIDv7).

- **The fraud check reads only what it needs.** It was more than half of core's work for a payment, which nobody had guessed until
  [the profiler](0034-we-can-see-which-code-is-busy.md) showed it: 15% more payments in rounds that took turns with the version before.

It is 7 times as fast, not the ten we aimed for. That is with small books. With 102 million ledger lines and the customers who are in them, one machine takes about
447 a second. The [decision](0024-payments-that-arrive-together-share-a-transaction.md) says what is in the way
and what we would not give up for it.

## Overload: payments go first

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/overload-dark.svg"><img src="../images/overload-light.svg" width="100%" alt="Overload. As requests queue at edge_api it turns away the least important first: browsing from 35 percent full, opening a checkout from 70 percent, and payments only when it is full. Those turned away get a 503 that says when to come back. Behind it, core&#x27;s 256 threads, a fifth of them kept for paying, queue for 16 database connections for at most 4 seconds, and fraud checks have 8 connections of their own. At 200 requests a second, twice as many payments are answered as before."></picture>

- **Who may wait.** [`edge_api`](../../ruby/edge_api/app/lib/overload.rb) refuses browsing when its queue is 35% full, opening a checkout at 70%, and
  a payment only when it is full. Without that order, 52% of payments were answered at 200 requests a second; with it, all are.
- **When to come back.** Those refused get a `503` with `Retry-After`, and the website asks again by itself.
- **Queue for a connection, not for a thread.** Core takes 256 calls at once and lets them share 16 database connections. That raised payments from
  83 to 142 a second over 32 threads, because a short wait for a turn is cheaper than more transactions fighting in the database.
- **A fifth of core is kept for paying.** Lists and reports may use 80% of core's threads. Beyond that they are refused, and once there is room they come
  back over 3 seconds, not all at once. [`Reserve`](../../ruby/core/lib/jwallet/core/reserve.rb) follows the load shedder in Stripe's
  [Scaling your API with rate limiters](https://stripe.com/blog/rate-limiters) (Paul Tarjan), and like theirs it lets a call through when it has a fault
  itself and can first be run only to count (`CORE_RESERVE=observe`). Theirs watches a whole fleet; ours looks at the threads of one process, so it
  needs nothing shared.
- **Fraud checks cannot slow paying.** They have 8 connections of their own, 150 ms, and a breaker that opens after 5 failures. They add about 9 ms.

## Transactions that do not get in each other's way

| Choice | What it does |
| --- | --- |
| `SERIALIZABLE` everywhere | The result is as if payments ran one after another. When two collide (`40001`), the whole transaction runs again, up to 5 times, with random pauses |
| One lock order | Order, shop, wallets, balances, always in that order and by id, so two payments cannot wait for each other |
| One statement for all journals | The journals of a group, their postings and the balance changes are written by one CTE: one trip, and locks held briefly |
| No network calls inside | Anything that talks to Stripe is a [workflow](life-of-a-payment.md), never part of a transaction |

## Reports: years added up while the owner waits

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/exact-dark.svg"><img src="../images/exact-light.svg" width="100%" alt="How a report from ClickHouse is exact although ClickHouse is seconds behind. Core commits sales to CockroachDB. A changefeed sends the id of every journal to Kafka, and from time to time says that everything up to a moment has been sent. The reports feed reads what those journals did from the ledger, writes it to ClickHouse, and then notes the moment. A report takes everything committed up to that moment from ClickHouse, and the seconds after it from the ledger, so no sale is missing and none counts twice. An audit compares each shop&#x27;s rows with the ledger&#x27;s balances, and the stored days in CockroachDB answer when ClickHouse cannot."></picture>

Shops' reports are added up in ClickHouse, which keeps each column of the ledger together, from a copy that is seconds behind. What was committed after
the copy's last moment is taken from the ledger itself, so the sale of a second ago is in the report.

| The month's report of a shop with 1.5 million sales, beside the month before | From stored days | From ClickHouse |
| --- | --- | --- |
| One person asking | 244 ms | 80 ms |
| 8 at once | 790 ms | 390 ms |
| One, after 8,100 sales in the last hour | 941 ms | 157 ms |
| Two years in one report, one person, after an ordinary hour | 304 ms | 363 ms |

The busier the shop is right now, the more it helps, because the last hour was what a reader waited for. Finished days were quick already,
so for a year or more there is no difference. All figures: [scorecard](../scorecard.md#reports-from-clickhouse).

How that stays exact, and what happens when any part of it is gone: [0032](0032-reports-from-clickhouse.md).

When ClickHouse cannot answer, finished days do, which CockroachDB keeps added up:

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/rollup-dark.svg"><img src="../images/rollup-light.svg" width="100%" alt="How reports stay fast and right. Every figure is a sum of ledger postings. Fifteen minutes after a day ends on the shop&#x27;s own clock, a schedule adds it up once and stores it by hour, item and account. Opening a report joins the stored days with today, added up at that moment by the same SQL. An hourly check compares stored days with the ledger."></picture>

A shop's finished days are added up once and kept; so are the hours of today that are over, once somebody looks. Only the last hour is added up while the owner waits, by the same SQL. Counters updated by each
payment were [turned down](0022-reports-are-sums-of-the-ledger.md): they would have brought the one long queue back.

## Python without its global lock

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/threads-dark.svg"><img src="../images/threads-light.svg" width="100%" alt="Reconciliation in free-threaded Python. Core leaves a job as a row, recon claims it, reads our books as a read-only user and Stripe&#x27;s lists at five requests a second, and compares them in several threads. Comparing 400,000 items takes 1.73 seconds with one thread and 0.71 with eight, 2.4 times faster. With the usual global lock more threads do not help: 2.12 seconds with one, 2.07 with eight."></picture>

`recon` compares our books with Stripe's. In ordinary Python only one thread computes at a time; the free-threaded build uses every
processor. A test fails if any library turns the lock back on ([0003](0003-python-is-read-only-for-money.md)).

## Years of business in the books

`jwallet-loadgen history` fills the database with 2.2 million customers, 20,000 shops, 44 million payments and 202 million ledger lines.

| 8 asking at once | Median | 99% |
| --- | --- | --- |
| Paying from the wallet | 112 ms | 211 ms |
| The wallet's home screen | 73 ms | 112 ms |
| The biggest shop's list of sales, 2.2 million of them | 48 ms | 80 ms |
| Adding up every balance and journal | 6 min 47 s in all | |

What keeps it that way:

- **`make check-queries`** runs every query against a database that believes each table has 20 million rows, and refuses one that would read
  a whole table.
- **A line is named after its journal.** Its id is the journal's with the line's number at the end, so the database, which keeps neighbours together and
  leaves out what they share, needs 28% less disk for the ledger.
- **Read first, then save.** A transaction that has read tens of thousands of lines is started over for what others write near them. So
  the job that makes reports reads a moment in the past, outside any transaction, and saves in a short one. One worker at a time has a shop.
- **Figures of very big shops are kept for a minute**, and one reader makes them again while the others see the last ones.
- **Sweeps work in pages** with a time limit, and carry on from where they stopped.
- **The biggest shop is still too slow in places**, such as its list of payouts. Its month's report was the slowest page of all until
  [ClickHouse](#reports-years-added-up-while-the-owner-waits) took it over. The [scorecard](../scorecard.md) has every page and what missed its target.

## What is kept in memory

| What | Where | For |
| --- | --- | --- |
| API key lookups | Redis | 60 s |
| Whether a customer's session was ended | Redis | 15 s |
| Rate limits by key, by address and by email | Redis | their window |
| Photos | Browser | a year, under a name that changes with the picture |
| The app's shell | Service worker | until the next version. Never a balance or a page about a person |

## Where the time goes

Every Ruby service says 19 times a second which line it is running, and the database which statement it is working on
([0034](0034-we-can-see-which-code-is-busy.md)). `make observe` collects it, and it shows in Grafana under Processor time.

```sh
make profile                                                       # every service, and the database by statement
make profile ARGS="--service core --under OrdersService#pay_with_wallet"    # one call, line by line
```

## Measure it yourself

| Command | Shows |
| --- | --- |
| `make perf` | Every journey against its target |
| `make ramp` | The highest load, and what happens past it |
| `make soak` | Half an hour of everyday traffic: 53,655 requests, none failed |
| `make check-queries` | Queries that would read a whole table |
| `make profile` | Which code and which queries use the processor |
