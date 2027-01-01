# Scorecard: speed, accuracy and uptime

Measured 2026-12-29 on one cloud machine (4 vCPU, 16 GB) that ran everything at once: the load generator, every service, and a
single CockroachDB node. Every result can be reproduced with the command given. What cannot be measured on one machine is listed
as a target, not as a result.

## Summary

These results come from several test runs, some of them later than the date above. The sections below say how each was measured.

| Test | Result |
| --- | --- |
| `core` killed at 30 requests a second | No customer impact. 0 confirmed payments lost |
| Every component killed in turn with everything enabled, twice | All 7,810 requests answered each time, 97.6% and 96.1% on the first try. 0 of 2,329 confirmed transactions lost |
| The only database server killed | 4.5-second delay. 0 confirmed payments lost |
| 65 injected failures in 10 minutes: kills, freezes, isolation and clock errors | 5,525 confirmed payments, transfers and refunds. 0 lost, duplicated or out of order |
| Primary of three simulated regions lost under traffic | Payments paused for 6.3 seconds until failover. 0 of 1,178 lost |
| Old ledger entries tampered with in 10 ways | The [signed log](architecture/the-books.md#signed-log) detected all of them |
| Busy shop moved to another database 8 times | 0 of 3,938 requests failed. Payments paused for at most 0.44 seconds each time |
| Group commit broken on purpose with 200 customers waiting | Disabled automatically in 0.15 seconds. 16 customers had to retry. All 200 paid exactly once |
| 22 bugs planted in new versions, one at a time | [Shadow testing](architecture/0031-a-new-version-must-give-the-same-answers.md) found all of them before release |
| Twice the capacity of one machine | Payments are prioritised. Other requests are rejected within 0.9 seconds |
| Random payments, refunds and lost responses, compared with an independent ledger | Both match to the cent |
| 44 million payments and 202 million ledger lines | A payment takes 112 ms, within its target. Some pages of the largest shop miss theirs |

## Latency

Measured with `make perf` and 8 continuous clients. The second figure in each cell is the 99th percentile.

| Operation | Target: median / 99% | Measured: median / 99% |
|---|---|---|
| The wallet home screen | 90 / 250 ms | 64 / 108 ms |
| Opening a checkout link | 50 / 120 ms | 34 / 50 ms |
| Paying from the wallet | 160 / 350 ms | 101 / 178 ms |
| Sending money | 120 / 300 ms | 86 / 151 ms |
| A shop creating an order | 65 / 160 ms | 28 / 48 ms |
| A shop's list of 100 sales, a quarter of them refunded | 85 / 180 ms | 65 / 134 ms |
| A shop's balance | 32 / 90 ms | 15 / 27 ms |
| A shop's payouts | 25 / 60 ms | 11 / 21 ms |
| One payout of 1,000 sales, line by line | 350 / 800 ms | 201 / 355 ms |
| Paying out instantly | 250 / 600 ms | 159 / 226 ms |
| The till: creating a sale | 95 / 200 ms | 68 / 108 ms |
| The till: waiting for the customer to pay | 28 / 70 ms | 16 / 30 ms |
| The till: the customer opens the sale | 45 / 120 ms | 24 / 47 ms |
| The till: the customer pays | 240 / 500 ms | 177 / 288 ms |
| Paying with a reward | 180 / 380 ms | 121 / 228 ms |
| A buyer's rewards | 40 / 110 ms | 21 / 46 ms |
| A shop's rewards page | 120 / 250 ms | 82 / 145 ms |
| A month's sales report after a day of 600 sales | 800 / 1,700 ms | 304 / 564 ms |
| Opening a subscription plan's link | 115 / 220 ms | 68 / 116 ms |
| A buyer's subscription | 120 / 220 ms | 47 / 82 ms |
| A shop's subscriptions page | 330 / 600 ms | 113 / 211 ms |
| Joining a subscription and paying | 580 / 1,100 ms | 262 / 433 ms |
| Opening an online store | 200 / 450 ms | 39 / 79 ms |
| Ordering ahead, up to paying | 350 / 650 ms | 69 / 138 ms |
| A customer following an order | 90 / 200 ms | 18 / 28 ms |
| The staff's queue, 40 orders waiting | 250 / 450 ms | 63 / 150 ms |
| Searching the longest history a buyer can look through | 450 / 650 ms | 234 / 311 ms |
| A buyer's last twelve monthly statements | 85 / 180 ms | 41 / 75 ms |
| A buyer's spending by month | 115 / 280 ms | 56 / 134 ms |
| A till's total since the last closing | 200 / 400 ms | 66 / 148 ms |
| A month of staff hours, sales and tips | 180 / 380 ms | 54 / 92 ms |
| A shop's customers | 135 / 340 ms | 65 / 171 ms |
| Finding a customer | 135 / 300 ms | 67 / 110 ms |
| From payment to webhook delivery | 500 / 2,000 ms | 158 / 297 ms |

These were measured with no other load on the machine. Under load, latency is up to twice as high: paying out instantly took 156
and 210 ms in two runs on the version with gift cards, 264 ms with every background service running, and 1.5 seconds while
Temporal was down.

The payout page missed its target at first (445 ms). It scanned the whole ledger to find one payout's lines, so it would have
become slower with every payment. It now reads only its own lines. The daily release of money to shops and the lookup of a card
payment by its Stripe reference had the same problem, also fixed.

Everyday traffic, 30 requests a second for 30 minutes (`make soak`): 53,655 requests, none failed. Median 24 ms, 99% within 71 ms,
99.9% within 116 ms, maximum 206 ms. Latency did not increase over time, and the number of open files and threads was stable.
Core's memory rose from 140 to 154 MB; under heavier load afterwards it stabilised at 170 MB, so there is no sign of a memory
leak.

### Peak throughput

Measured 2026-12-30 on the same kind of machine, with the load generator, core and the database on it, without edge_api. Buyers
pay prepared orders at 200 shops, and each client sends its next request as soon as it has a response. The old and new versions
alternated on the same database; the figures are the medians of three rounds. The new version had two replicas of core; a second
replica did not help the old one. After each run every balance was recomputed. `jwallet-loadgen run --scenarios ready-orders`,
`test/load/README.md`

| | before | [group commit](architecture/0024-payments-that-arrive-together-share-a-transaction.md) |
|---|---|---|
| 32 clients, one core | 126 a second, 225 / 625 ms | 297 a second, 105 / 208 ms |
| 200 clients before, 300 now | 129 a second, 1,145 / 5,572 ms | 638 a second, 431 / 1,490 ms |
| Creating and paying the order, one shop, 32 clients | 79 a second, 230 / 495 ms | 241 a second, 90 / 141 ms |
| Sending money, 32 clients (not changed) | 177 a second | 173 a second |

**Second step, the same evening.** Fewer index entries per payment, ledger lines stored next to their journal, and prepared
statements ([the decision](architecture/0024-payments-that-arrive-together-share-a-transaction.md#the-second-step)). All three
versions alternated again, on copies of the same data, with 300 clients and more memory for the database than above, so the
figures can only be compared within this table:

| | first version | group commit | and the second step |
|---|---|---|---|
| Payments a second in three rounds | 95, 108, 128 | 618, 681, 731 | 723, 754, 929 |
| Latency in the median round, median / 99% | 2,052 / 8,267 ms | 427 / 689 ms | 391 / 590 ms |

**Target missed: the goal was a factor of ten.** The result is 7 times. At that load the CPU is saturated, mostly by the database,
which now uses about 2.8 ms of CPU time per payment. These figures are for core alone, with a small ledger and new customers. Over
HTTP the maximum load depends on the mix of pages and payments, see below.

**Throughput is lower with a large ledger.** On 31 December 2026 the same machine had 22 million payments and 102 million ledger
lines (the full dataset below did not fit next to everything else), and 300 of those customers at a time paid at shops they had
used before. The table compares alternating rounds before and after [three changes for large
ledgers](architecture/0024-payments-that-arrive-together-share-a-transaction.md#the-third-step-large-ledgers).
`test/load/regulars.py`

| payments a second, three rounds | before | after |
|---|---|---|
| 102 million ledger lines | 264, 282, 290 | 445, 447, 471 |
| median / 99% in the median round | 1,018 / 1,485 ms | 644 / 1,001 ms |
| The same with 1 million payments in the ledger, the last two rounds (in the first the database had just started) | 503, 583 | 574, 612 |

**Fourth step, 1 January 2027.** [Profiling](architecture/0034-we-can-see-which-code-is-busy.md) showed that more than half of
core's CPU time per payment was the fraud check, which now reads only the columns it needs. Small ledger, 300 clients, five
alternating rounds. The machine was slower than on the 30th, so the figures can only be compared within this table:

| | before | after |
|---|---|---|
| Payments a second in five rounds | 637, 640, 641, 643, 654 | 686, 687, 734, 794, 810 |
| Median / 99% in the median round | 462 / 1,455 ms | 386 / 993 ms |
| CPU time per payment, core / database | 1.45 / 3.10 ms | 1.14 / 2.43 ms |

## Large datasets

The figures above are for a small database. These are for a database with two years of data, 30 December 2026: 2.2 million
customers, 20,000 shops, 44 million payments, 3.3 million transfers and **202,246,298 ledger lines**. Note that 202 million is the
number of ledger lines, not payments: each payment writes three, and top-ups, releases and payouts write the rest. The data is
synthetic but realistic: shops in different trades with their own prices, opening hours and seasons, regular customers, refunds,
disputes and stamp cards. The largest shop has 2.2 million sales, and the shop pages below are measured for that shop.
`jwallet-loadgen history`, `test/load/README.md`

One machine with 4 processors and 16 GB ran the database, the services and the load generator. The results are from the third of
three rounds, so frequently used data was cached.

| operation, 8 concurrent clients | target: median / 99% | measured: median / 99% |
|---|---|---|
| The wallet home screen | 90 / 250 ms | 73 / 112 ms |
| Paying from the wallet | 160 / 350 ms | 112 / 211 ms |
| Sending money | 120 / 300 ms | 107 / 247 ms |
| Opening a checkout link; a shop creating an order | 50 / 120; 65 / 160 ms | 48 / 77; 23 / 37 ms |
| Paying out instantly; the till: the customer pays | 250 / 600; 240 / 500 ms | 164 / 391; 141 / 213 ms |
| A shop's list of 100 sales; its balance | 85 / 180; 32 / 90 ms | 48 / 80; 18 / 31 ms |
| Finding one of the largest shop's 361,594 customers | 135 / 300 ms | 54 / 97 ms |
| All other till, online store and subscription operations | as above | all within their targets |
| The largest shop's customers | 135 / 340 ms | 61 / **1,627 ms**. Once a minute one request waits while the cached figures are recomputed. The very first load, with 8 clients, took 6.3 s |
| Its rewards page | 120 / 250 ms | 104 / **412 ms** |
| Its payouts, 100 of them | 25 / 60 ms | **46 / 86 ms** |
| One payout of 10,728 lines | 350 / 800 ms for 1,000 sales | **355** / 781 ms. The first load took 5.4 s; its summary is then cached |
| A month's sales report compared with the previous month | 800 / 1,700 ms | **3,172 / 4,244 ms**, about 440 ms with one client. The last hour and half a day of the other month are aggregated on request. Since then [ClickHouse](#reports-from-clickhouse) does this |
| Searching the longest history a buyer can look through | 450 / 650 ms | **1,207 / 1,552 ms**, about 450 ms with one client. It searches at most 2,000 payments |
| Spending by month, for a customer with 5,509 purchases in half a year | 115 / 280 ms | **598 / 1,215 ms**, about 170 ms with one client and 45 ms for other customers |

26 of the 33 pages and actions meet their targets, including all that take or send money. The 7 that do not are for one very large
shop or one very active customer. In the round right after a restart, the 99th percentile of the wallet home screen was 520 ms,
because nothing was cached yet.

Not measured here: webhook delivery.

| background work | measured |
|---|---|
| Loading the data, including the database's own statistics | 89 minutes, 48 GB on disk |
| Recomputing every balance and every journal | 6 minutes 47 seconds. All match to the cent, also after three rounds of the payments above |
| The daily release of money to 14,624 shops with pending funds | 13 minutes 27 seconds |
| Two years of reports for the largest shop, once | 9 minutes |
| Its customer list, from 2.2 million sales, once | 42 minutes, with other tests running at the same time |

Reports and customer lists were created only for the measured shops, not for all 20,000, because of limited disk space.

Problems fixed at this size:

- **A report job that failed.** A transaction that read tens of thousands of lines was restarted whenever a concurrent write
  touched the same range, and failed after five attempts. It now reads from a historical snapshot first and then saves in a short
  transaction.
- **The ledger's size.** A line's id is now derived from its journal's id, so it takes almost no additional space: 28% less disk
  for the ledger, in production too.
- **Pages that recounted everything on each request:** the customers of a large shop, a payout's summary, the completed hours of
  the current day, and a shop's whole month only to show its rates.
- **Concurrent first loads of the customers page** all counted the same 2 million visits, and all failed. Now one request counts
  and the others wait for its result.

An earlier set of 20 million payments found full table scans in pages and jobs, failures in a new shop's first payments, and
rejected customers when several joined the same plan at the same moment. Since then `make check-queries` rejects queries with a
full table scan before they are merged.

Then 99,245 payments at 200 shops and 423,674 transfers were processed on top of that earlier set, concurrently, in 80 minutes
(`jwallet-loadgen run --scenarios many-shops`). None failed, and 43,971 more transfers were correctly declined because of
insufficient funds. Every wallet and shop balance matched the sum of the requests to the cent, and the existing 20 million
payments were unchanged. This was not repeated on the larger set.

### Reports from ClickHouse

31 December 2026, the same kind of machine with a smaller synthetic dataset, to leave room for ClickHouse: 30 million payments and
139,179,576 ledger lines. The largest shop has 1.5 million sales. The test requests its monthly report compared with the previous
month, over HTTP, after 600 sales in the last hour. The two sources alternated, twice each, on the same database ([how it
works](architecture/0032-reports-from-clickhouse.md)):

| median / 95% | from stored days in CockroachDB | from ClickHouse |
|---|---|---|
| One client | 244, 243 / 276, 355 ms | 89, 77 / 119, 137 ms |
| 8 clients | 783, 795 / 1,198, 1,101 ms | 395, 389 / 597, 560 ms |

This is a different dataset from the table above, so the 390 ms cannot be compared with its 3,172. The stored days are slow
because the last hour is aggregated on request. The same report inside core, measured once each way:

| | from stored days | from ClickHouse |
|---|---|---|
| A month, after an ordinary hour | 365 ms | 76 ms |
| A month, after 8,100 sales in the last hour | 941 ms | 157 ms |
| A year, after an ordinary hour | 213 ms | 208 ms |
| Two years, after an ordinary hour | **304 ms** | 363 ms |

So there is no gain for long periods of completed days, which were already aggregated.

- **The figures are the same.** Five periods, up to all 1,507,750 sales, were queried from both and compared field by field, to
  the cent.
- **Little effect on payments.** 1,500 payments at that one shop, alternating with and without the feed: 143 and 136 a second
  with, 146 and 140 without. The changefeed ran in both cases, so its own cost is not included.
- **Replication lag:** 5 to 8 seconds here. Reports are still up to date, because the remaining seconds are read from the ledger.
- **Size:** 135 MB for the shop's 1.5 million sales and those of 182 other shops. ClickHouse used 825 MB of memory.
- **Initial load:** 6 and a half minutes for that shop. Not all 14,000 shops were loaded: at that speed it would take hours, and
  each shop's reports come from the stored days until it is loaded.

Problems fixed at this size: shops were loaded at the database's lowest priority, which on a busy machine processed only one small
shop every two seconds. Shops whose reports are being read are now loaded at normal priority, about five times faster. A report
ran five sequential ClickHouse queries, and now runs four smaller ones in parallel. Completed months are merged into one part,
which halved the time for two years.

### The data lake

1 January 2027, one cloud machine with 4 processors that also ran the database: 20 million synthetic payments with 37 million
journals and 94,270,504 ledger lines, 173,681,300 rows in all ([how it works](architecture/0040-a-lake-for-all-of-history.md)).
Spark had a 1 GB heap, and its container used up to 2.7 GB.

| | measured |
|---|---|
| The first load, from nothing | About 23 minutes: 10 min 39 s to read it from the database at the lowest priority, about 10 for Spark to sort and write it, 1 min 46 s to validate the whole ledger. The run was interrupted twice: once Spark ran out of memory, which is fixed, and once the disk was full. Both times it resumed where it had stopped |
| Its size | 7.8 GB, where CockroachDB counts 39.6 GB for the same tables and their indexes |
| Incremental load, every five minutes | 2 s when nothing happened, 11 s with 28 payments, 37 s with 684 (9,581 rows in all nine tables) |
| Every row compared with the database | 18 and a half minutes, at the lowest priority and with other tests running. 0 differences |
| The balance of every account type on 30 June 2025, from 19.8 million lines | 25 s. Identical to the database to the cent |
| How many of 4.5 million first-time customers of a shop returned within 30, 60 and 90 days | 2 minutes |

**Effect of the first load on payments.** 20 requests a second, a mix of payments and pages, with the reading of the ledger lines
paused and resumed every 20 seconds:

| median / 95% / 99% | while reading | while paused |
|---|---|---|
| Everything | 27 / 49 / 94 ms | 26 / 42 / 52 ms |
| Paying | 38 / 79 / 94 ms | 36 / 46 / 54 ms |

1,421 requests, and none failed.

**The database can run these queries too.** It took 22 s for the balances of that day, and 4 min 41 s for the returning customers.
On one machine the lake is not faster for balances. Its benefits are that such queries do not compete with payments for resources,
and that the history remains available if old data is removed from the database.

Problems found and fixed at this size:

- Changefeeds that sent the existing rows used up the database's query memory.
- Spark needed temporary disk space twice the size of a table, and more memory than it had. It now writes 1 GB at a time and frees
  it afterwards.
- Validating the ledger scanned the lines four times, and now scans them twice.

**What can be tested on one machine.** Ledger correctness and the amount of data each page reads can be verified, because they do
not depend on the machine. Throughput above about 200 transfers a second cannot, since the load generator, the services and the
database share 4 CPU cores, and neither can the loss of a real machine. That would need three database machines with 8 cores each,
two or three for the services and one or two for the load generator: about $2 to $2.50 an hour at list prices (AWS, us-east-1,
December 2026) plus disks, so $10 to $20 for an afternoon. No cloud machines were rented.

## Ledger engine

[A dedicated ledger engine](architecture/0029-a-ledger-engine-of-our-own.md), compared with the ledger part of core and
CockroachDB (`Ledger.book`: journals, lines and balances, no orders, events or fraud checks). Same machine, 31 December 2026: 4
CPU cores shared by the engine or the database and the load generator. A payment is one journal of three lines, from one of 10,000
buyers to one of 200 shops plus our fee, and counts once it is on disk. All variants alternated for three rounds of about 6
seconds; the table shows the median, with the lowest and highest in brackets. After every run all balances were recomputed: none
was wrong. `make engine-bench`, `test/load/ledger_only.rb`

| payments recorded a second | 300 concurrent payments | latency, median / 99% | 4,000 to 8,000 concurrent | latency, median / 99% |
|---|---|---|---|---|
| CockroachDB, through core's ledger | 3,770 (3,074 to 4,065) | 76 / 153 ms | 4,706 (3,623 to 4,867) | not measured |
| **The engine, with a replica** (1 January 2027) | **38,990** (38,564 to 40,998) | 7.5 / 13.3 ms | **229,544** (221,395 to 239,526) | 28.2 / 110.9 ms |
| The same rounds without the replica | 55,534 (54,192 to 56,003) | 5.0 / 12.2 ms | 246,163 (231,011 to 250,058) | 27.6 / 52.1 ms |
| Without a replica, standard Python 3.14 | 14,860 (14,274 to 15,626) | 19.7 / 33.4 ms | 137,003 (135,679 to 153,345) | not measured |
| Without a replica, free-threaded Python 3.14t | 50,526 (38,586 to 51,077) | 5.5 / 14.4 ms | 230,110 (197,946 to 262,629) | 29.8 / 66.9 ms |

**The engine is about 10 times as fast with 300 concurrent payments,** and 49 times when payments arrive in batches of a thousand.
With the replica, the default, a payment counts only once both logs have it on disk, so [no confirmed payment is
lost](correctness.md#simulation-testing-of-the-ledger-engine) when one of the two is corrupted. Without it the engine is 13 times
as fast as the database, but the newest payment is on one disk only. The two rows of 1 January were measured alternately, about a
day after the others, on the same kind of machine, which was some 10% faster that day. Machine speed also varies over time: three
more rounds with the replica, an hour later, gave 45,796 to 47,655. We quote the lower figures. For the engine, the 300 are
connections that send one payment and wait for the response; for the database they are 4 transactions of 75, without the network,
which favours the database. The best database result, with warm caches, was 5,899 a second; compared with that, batches are 39
times as fast. Free-threaded Python is 3.4 times as fast with 300 connections, and 1.7 times with batches.

**jwallet as a whole would not become 10 times faster with it.** Recording the ledger entry is one part of a payment. Complete
payments, with order, event, idempotency key and fraud check, reach [754 a second](#peak-throughput), and those parts would
remain.

| test | result |
|---|---|
| Half a minute of continuous load, in batches, without a replica | 234,267 a second, latency 27 / 77 ms, 274 ms for 99.9%. 7 million journals, 1.3 GB in memory |
| Restart after that | 15 s |
| Engine and replica killed, 32 times in 30 seconds, on a real disk (`make engine-drill`) | 755,341 journals. Every confirmed one was present exactly once on both |
| The very last record corrupted, with no record after it | The replica detected and restored it |
| The engine's data folder deleted | The replica took over, every balance was correct |
| One corrupt block in its log | It refused to start, recovered the record from the replica, and every balance was correct |
| Following the real ledger while core's own ledger tests ran, with the engine and the comparison process both killed | 75,595 balances, all identical to the cent |
| One cent added manually to one of 157,325 balances in the database | Detected at the next full comparison (every 10 minutes), with the account and both amounts |

**Problem found:** a pause of 20 seconds that did not appear in short runs. The engine wrote its own snapshots, which blocked the
log from switching to its next file. A separate process now creates snapshots from completed files.

**Limits of this test.** The cloud machine's disk confirms a sync in 0.07 ms, which suggests a battery-backed cache; on a slower
disk latency is higher. The load generator and the engine shared the CPU. The engine and its replica shared one machine and one
disk: with two machines each record also needs a network round trip.

`/demo/race` replays two runs of 1 January 2027, on the same kind of machine: the time each took to have 50,000 payments on disk,
the engine with its replica on the same machine. The median of three rounds was 13.5 s for CockroachDB (13.3 to 13.9) and 1.4 s
for the engine (1.2 to 1.5), so 10 times as fast. `TIMES=FILE GROUP=75 LANES=4 SECONDS=18` before `ledger_only.rb`, and
`jwallet-engine bench --connections 300 --each 1 --times FILE` with `serve` and `copy` running.

## Live shop migration

One shop with 20,000 existing sales moves from one CockroachDB cluster to a separate one and back, four times, during payments: 15
a second at this shop, 5 at another shop. Both clusters, two replicas of core, the mover and the load generator share one machine,
so the results are for a machine under load. The idea is
[Stripe's](https://stripe.dev/blog/how-stripes-document-databases-supported-99.999-uptime-with-zero-downtime-data-migrations);
what we changed is in [0025](architecture/0025-a-shop-can-change-databases-while-it-sells.md).
`make move-up move-drill move-kills`

| test (2026-12-30) | result |
|---|---|
| Requests that failed or had to be retried | **0 of 3,938**, among them 1,738 payments and 214 refunds |
| Pause in payments during a cutover, 8 cutovers | 0.33 to 0.44 s. Most of it, 0.3 s, is waiting for confirmation that the copy is complete |
| Payments during a cutover | 18. Median 0.54 s, maximum 1.0 s |
| Payment latency at the shop before the move; on the other cluster; after the return. Median / 99% | 83 / 399 ms; **171 / 633 ms**; 63 / 415 ms |
| Payment latency at the other shop | 64 / 342 ms |
| The initial copy | 121,033 rows in 20 s, without locks |
| The mover killed just before each of 5 steps, in both directions, and core killed 5 times | 3,704 payments and 466 refunds confirmed, **0 lost, duplicated or incorrect** |
| Time until the shop accepted payments again after such a kill | At most 1.8 s, without manual action: the waiting payments rolled back the cutover |
| Model check of every order of the steps, including movers that crash or pause during a cutover. `proofs/check.py moving` | All 165,304 states are correct. Three injected faults are detected |

Paying at a shop on another cluster takes two to three times as long, because the money moves between clusters. In the kill test
276 requests had to be retried, all because the core replica they were connected to had been killed.

**Faults found and fixed:** a refund right after a sale was permanently refused, because the first copy it queried had not
received the sale yet; a successful refund returned "not found"; a copy whose lag kept growing under load; in the model, a mover
that paused during another mover's cutover and then overwrote new data with old; and refunds that queued for a minute on a newly
loaded database. Its table statistics still showed an empty table, so each refund did a full table scan. These queries now specify
the index, and full scans are not allowed.

**Limits of this test.** Only shops whose sales are orders paid from a wallet can move so far; all others are refused with a
reason. The two clusters were single servers on one machine, so network latency and server loss were not covered. Only one shop
moved at a time, and the test lasted minutes, not days.

## Cells

Three cells, each with its own database (limited to one CPU core), core and mover, on the same kind of machine. Requests arrive at
random intervals, independent of earlier responses, through one caller with 48 threads, as in edge_api. The ideas come from
[AWS](https://docs.aws.amazon.com/wellarchitected/latest/reducing-scope-of-impact-with-cell-based-architecture/reducing-scope-of-impact-with-cell-based-architecture.html),
[Slack](https://slack.engineering/slacks-migration-to-a-cellular-architecture/) and
[Google](https://www.usenix.org/conference/osdi16/technical-sessions/presentation/adya); the design is in
[0037](architecture/0037-cells.md). `make cells-up cells-break cells-busy`

**One cell fails three times**, for 12 seconds each: everything in it is killed, then frozen, then only its database is frozen.

| test (2026-12-31) | result |
|---|---|
| Payments that did not depend on it and succeeded on the first try | **834 of 834** |
| Their latency before; while it was killed; frozen; its database frozen. Median / 99% | 47 / 181 ms; 51 / 325 ms; 44 / 136 ms; 42 / 396 ms |
| The same in the seconds after it was killed, while it restarted and its clients retried | 63 / 1,340 ms |
| Maximum latency of payments that did depend on it | 20 s |
| All 1,527 payments and 78 refunds compared with the ledgers of the three cells | **0 lost, duplicated or incorrect** |

**One cell gets six times the load**, 18 payments a second, which is close to its database's limit. Wallets are spread over all
cells.

| test (2026-12-31) | result |
|---|---|
| Time until the first shop had moved automatically | 37 s, including the 20 s measurement window |
| Shops moved, of 8 | 3, to two different cells. Each was paused for 0.55 to 0.64 s |
| Its database load at the peak, and on average afterwards | **91%, then 61%**, with the same number of customers |
| Database load of the other two before, and afterwards | 24% and 33%, then 40 to 65% |
| All 2,224 payments and 148 refunds compared with the ledger | **0 lost, duplicated or incorrect** |

**Faults found and fixed:** a full cell redirected its requests to the others, which overloaded them too; requests waiting for a
frozen cell used up every thread of the caller; on an overloaded database a changefeed makes no progress, so the shop that had to
move could not; a changefeed that repeats events could briefly revert a copy to an older state, which the balance check before the
cutover detected and aborted; and a cell that froze in the middle of a payment to another cell kept rows locked there, so that 1
of 871 payments in the healthy cells waited for 8 seconds in one of four runs. The table is from before that last fix; in a repeat
after it, all payments in the healthy cells again succeeded on the first try.

**A harder test, which it does not pass:** the same with only one in three customers paying in the cell of their wallet, so that
two thirds of all payments go between cells. While the cell was down or frozen, 4 of 299 payments in the healthy cells had to be
retried. After its database resumed for the last time, all waiting clients retried at once, and 37 of 98 had to retry again. The
ledger was correct. `LOCAL=34 make cells-break`

**Limits.** While shops move out, service in the busy cell is degraded: 4 in 100 of its payments had to be retried, and 1 in 100
took over 3.5 s. In the other cells 5 of 301 had to be retried as well, because many of the paying wallets are there. The three
small databases ran on one machine without network latency, and the test lasted minutes, not days.

**Variation between runs.** The table shows one run, the one `/demo/cells` replays, and is not representative of every run. Two
more of that length on the final version ended with the busy database at 70% and 87%: only two shops had moved by the end, and up
to 26 in 100 of the busy cell's payments had to be retried. So one run was extended to four and a half minutes. Four shops moved,
the last after two and a half minutes, and the database load fell from 92% to 67% on average. All 6,636 payments were correct, and
4,590 of 4,830 at the busy cell's shops succeeded on the first try. `SETTLED=100 make cells-busy`

## Fraud checks

A backtest on six months of the demo's history (`ruby/core/bin/risk-replay --places` on its database), and on simulated attacks,
20 of each kind.

| test | result |
|---|---|
| False positives: honest payments, top-ups, transfers and payouts blocked or held | 0 of 3,163, so probably under 0.1%. The first run found 123: one rule was too strict for customers who had once disputed a payment. A shorter history, with newer customers, then showed 3 of 939: new customers who sent a friend $50 to $75 of money just added by card, from a second browser. That rule now starts at $100, and that history has no false positives (2 large sales to unknown customers are held, as intended). The trade-off: a fraudster who sends under $100 at a time triggers fewer rules. Demo customers behave more regularly than real ones, and the rule was tuned on the same data, so expect a higher rate in production |
| Card testing: from one browser, from a new network each time, through a new account | 91%, 74% and 89% of the valid stolen cards were refused, so the attacker did not learn that they work |
| A busy cafe with one shared Wi-Fi: 90 payments in an hour, one in ten declined, while one attacker there tries a new card every 15 seconds | From one browser: nobody else is blocked, and the attacker is blocked from the fifth card on. With the browser data cleared for every card: payments at the till still work, but new customers paying on the shop's web pages can be refused for up to an hour. Before, four declined cards blocked every new customer on that Wi-Fi, at the till too |
| Card testing from one network with a new browser each time; a shop testing cards on its own till | 80% and 78% refused, the first unchanged from before |
| A compromised account sends money to a new recipient, or makes purchases | All transfers held. 75% of large purchases held |
| A stolen card used for a top-up that is sent on; a new shop with fake sales | All held |
| Many victims tricked into paying one new account | 58% stopped: the first five get through |
| One small purchase with a valid stolen card | 0%. It has no suspicious features. The bank's own checks and the dispute process cover this |
| Added latency, one payment at a time | 9 ms median, 10 to 18 ms at the 95th percentile |
| The same with 8 continuous clients, two runs with and two without | Paying 100 to 102 ms without, 114 ms with. Sending money 88 to 96 ms without, 102 ms with. Both stay within their targets |

### Cross-payment fraud detection

The additional detection by Flink across all payments ([0028](architecture/0028-fraud-across-payments.md)). Measured 2027-01-01 on
the same kind of machine.

| test | result |
|---|---|
| Flink's worker, its job manager and Kafka killed during payments that include fraud patterns. `make fraud-drill` | Two runs: 49 of 49 and 46 of 46 patterns detected, no false positives. The last was detected 16 and 19 s after the payments ended; a crash delays findings but loses none |
| Distributed attacks, 20 of each kind (`ruby/core/bin/risk-replay --watch`), stopped by core alone and with Flink | A stolen card tried once at each of many shops: 0% and 90%, with no other guests paying at that time, so an easy case. Rapid pass-through: 0% and 60%. Account takeover from one network, and card cash-out to or from one person: 0% and 67%. The first payments always go through. Results for the attacks above did not change |
| Six months of the demo's history through the same patterns | Of 3,603 honest checks none was blocked. The one pass-through chain planted in it was detected. The history has only 135 transfers, so it is not conclusive for transfers |
| Time from the last transfer of a chain until core has the finding, 40 measurements | 0.96 s median, 1.8 s at the 95th percentile |
| Catching up after a long outage | 61,455 checks in 23 s, including Flink's startup |
| 8 continuous clients, four runs with and four without, alternating | Paying from a balance 83 ms median, and 82 ms without. **Sending money 97 ms, and 85 ms without**: no step was added to a transfer, but Flink, Kafka and the changefeed share its 4 CPU cores. The 99th percentile stayed under its limit of 300 ms in three of the four runs, and was 345 ms in the other |
| Memory | About 1.3 GB |

## Accuracy

Target: the ledger is never wrong, not by a cent.

| test | result |
|---|---|
| Random transfers, payments, concurrent refunds and holds, with lost responses, duplicate requests and replays, compared with an independent ledger. `make fuzz` | Match to the cent. The last three runs made 1,698 payments, 1,665 transfers and 1,131 refunds |
| The same, while core is killed every 9 to 12 seconds or the database is killed | **Found a fault, now fixed.** A transfer could go through after its sender was told it was declined, if a duplicate of the request arrived late. The ledger balanced, but a buyer who sent it again would have paid twice. A refusal is now final |
| Verification of that test: two faults injected into core | Both detected: half a cent rounded the wrong way, and a repeated request executed twice in 2% of cases |
| Confirmed payments and transfers looked up in the database, across every run on this page | 28,759 confirmed, 0 missing |
| Random faults in databases, core, the network and clocks, 65 in 10 minutes, while a checker compares every client's responses with the ledger. `make torture` | 5,525 confirmed, 31,812 refused: none lost, duplicated, out of order or incorrect. [What this proves](correctness.md) |
| Model check of transfers, payments, refunds, payouts and card payments, in every order of events of a small model. `make prove` | Holds, in up to 2,419,427 states. **Found a fault, now fixed**: a payout could be returned to the balance although Stripe had sent it, if our Stripe key stopped working at the wrong moment |
| A shop's report requested right after a sale, while the feed, Kafka and ClickHouse are killed, the changefeed is cancelled and every table in ClickHouse is dropped. `make reports-drill` | 1,656 reports during 3,127 sales: each contained exactly the confirmed sales. Three injected faults were all detected. **Found a fault, now fixed**: a shop that was reloaded while its old rows were being deleted lost part of its copy, until the next audit would have detected it |
| Injected faults detected by `make prove` and `make torture` | 18 of 18 in the models, 7 of 7 in the real core |

### Shadow testing

Before a release, the same requests are sent to the new and the running version of core on isolated copies of the database, and
every response and every table is compared ([decision 0031](architecture/0031-a-new-version-must-give-the-same-answers.md)).
Measured 2026-12-31 with simulated customers on the machine described above.

| | |
|---|---|
| The running version against the same code (`deploy/shadow/try.sh`) | 3,868 responses of 79 kinds, 1,872 of them to calls that change data. **None differed**, nor did any table or balance |
| Share of original responses reproduced by the running version on its copy | 98.5% |
| 22 new versions with one injected fault each (`make shadow-mistakes`, 60 seconds of replay) | **All 22 detected** |
| Overhead of recording in core | 7.5 µs a request while a trial reads, under 1 µs otherwise. Maximum payments a second, 4 alternating runs each: 368 with it, 377 without, which is less than the variation between runs (341 to 400) |

The injected faults, the difference that revealed each, and after how many responses. "All" means that it was found only in the
comparison at the end.

| fault in the new version | difference | responses |
|---|---|---|
| Rounds the fee down | a payment's fee, 67 became 66 cents | 51 |
| Posts the fee to the wrong income account | ledger: the balance of a jwallet account | all |
| Sends no events for payments in a group commit | database: events are missing | all |
| Omits the fee from the event | database: event contents | all |
| Renames an error code | `insufficient_funds` became `insufficient_balance` | 9 |
| Shows one shop the orders of all shops | another shop's order in the list | 513 |
| Reports another page after the last one | the link to the next page | 1,540 |
| Allows a negative wallet balance | a refused payment went through | 98 |
| Ignores completed refunds in the remaining refundable amount | the refundable amount | 389 |
| Accepts a used idempotency key for another payment | a refused request succeeded | 59 |
| Does not store a refusal | database: a request is missing | all |
| Lists the oldest sales first | the order of the list | 1,134 |
| Allows a transfer to oneself | a different refusal | 1,078 |
| Does a full table scan to find one order | 22.7 became 366 ms | all |
| Rounds a discount up | an order's price, 1,065 became 1,064 cents | 100 |
| Returns a balance that is one second stale | a subscription that could not be paid | 65 |
| Expires a sale at the till after 10 minutes, not 15 | the sale's expiry time | 125 |
| Requires one more stamp on a card | the reward earned, 200 became 0 cents | 379 |
| Mixes up the responses within a group commit | another payment's fee | 231 |
| Does not return a reward on a refund | a refund that failed | 600 |
| Migration: a new column without a default | the migration fails on real rows | none needed |
| Migration: changes the rate of every shop | a payment's fee, 93 became 94 cents | 230 |

The first round detected only 18, two of them for the wrong reason. Three were missed because the simulated traffic did not use
the affected functions: reading a full list, collecting stamps, or concurrent payments. One required an order paid with a reward
to be refunded. This is the limit of the method: **a trial only covers the functions used while it runs.** Three false positives,
all caused by the execution order on the copies, were also found and fixed.

**It has already found a real fault** in the running version: a customer's list of shops was sorted by whole seconds, so the order
of two shops visited in the same second could change between requests. This is fixed, and in the next version 3,129 of 3,129
responses were identical.

### Tamper detection

This test covers deliberate manipulation. `make tamper-drill` starts a separate database, writes and seals 3,000 payments with the
real processes, and then changes them with full database rights. Three checks run afterwards: a standard ledger check (does every
entry sum to zero?), the nightly check of the [sealed log](architecture/0023-the-books-are-sealed.md), and a customer's device
that verified a payment before the attack and verifies it again. The drill fails on any missed detection or false positive.

| attack with full database access | standard ledger check | nightly log check | customer's device |
|---|---|---|---|
| None | no finding | no finding | no finding |
| Adds a cent on one side of a payment | **detected** | **detected** | **detected** |
| Doubles a payment on both sides | missed | **detected** | **detected** |
| Moves a payment back by one second | missed | **detected** | **detected** |
| Redirects the money to another account | missed | **detected** | **detected** |
| Deletes a payment | missed | **detected** | **detected** |
| Inserts a fake payment, dated yesterday | missed | **detected** | missed: it is not their payment |
| Changes a payment and its hash in the log | missed | **detected** | **detected** |
| Removes a payment from the ledger and the log | missed | **detected** | **detected** |
| Writes a new root without the signing key | missed | **detected** | **detected** |
| Steals the key as well, rewrites the whole log and signs it | missed | missed | **detected** |

The last row shows why an internal check is not enough, and why receipts can be verified externally. A device without an earlier
checkpoint would not detect it.

Cost, on the same machine:

| | |
|---|---|
| Maximum wallet payment throughput, with and without sealing (`jwallet-loadgen api --journeys pay`, 10 seconds each, alternating) | 31.9 a second with it (3 runs), 32.0 without (4 runs): no significant difference. **The first runs were 7% slower.** Since then sealing runs at the lowest priority, in the database and on the machine |
| From a payment to its signed seal, at 30 requests a second (`jwallet-loadgen steady`, 1,293 journals) | 50% within 1.4 s, 99% within 4.6 s. At maximum load it lags by up to 30 s and catches up afterwards |
| Sealing a backlog, one process | 3,253 journals a second |
| The nightly check of every hash, 31,961 journals (three runs) | 4.8 to 5.4 s, about 6,500 a second. 3,757 on one thread instead of eight |
| Proof that one of 20,000 entries is in the log, and that the log only grew | 26 ms and 9.7 ms |

## Fault tolerance

30 requests a second throughout. "Impact" is the time from the first failed or slow (over 1 second) request to the last. A failed
request is one that had to be retried; all retries succeeded. `make kill-drill`

| component lost | target | impact | failed first tries | confirmed payments lost |
|---|---|---|---|---|
| core (ledger and payments) | under 5 seconds | none | 0 (24 before) | 0 of 686 in the run |
| edge_api (public API), one replica | under 5 seconds | 1.0 s | 30 | 0 |
| Redis | no impact | 2 requests took just over a second | 0 | 0 |
| CockroachDB, its only server | under 10 seconds | 4.5 s, one request took 12 s including retries | 35 | 0 |

### Multiple replicas

The table above is for one replica of each component. With three database servers and two replicas of each service, at the same 30
requests a second (`make copies-drill`; the last column is a small Kubernetes cluster with `components/copies`):

| component lost | impact | failed first tries | payments lost | on Kubernetes |
|---|---|---|---|---|
| One replica of core, killed | none | 0 | 0 | none |
| One replica of edge_api, killed | none | 0 | 0 | 4 in-flight requests had to be retried |
| A database server, graceful shutdown, as in an upgrade | none | 0 or 1 in 5,000 | 0 | none |
| A database server, killed | a delay of 3 to 5 s | 0 to 15, with a retryable error | 0 | the same |
| A database server, isolated from the network | a delay of 6 s | 18, with a retryable error | 0 | not tested |
| A release of core and edge_api | | | | none: 0 of 4,133 failed |

The delay is CockroachDB's failure detection: it waits before another server takes over the lost server's ranges. Shorter timeouts
gave no reliable gain and risk unnecessary failovers. So killing a database server causes a short delay, but no data is lost and
no error appears on the website, which retries automatically.

Changes that were needed: core retries a request when its database server is lost; callers balance their requests between the
replicas of core; and health checks no longer queue behind requests, because a pause in the database made them fail and removed
healthy replicas. That fault alone turned a 5-second delay into 158 failures.

### Expiring database credentials

On Kubernetes every process has its own database user that expires after an hour ([how it
works](architecture/0039-database-logins-that-expire.md)). One run of each test, on one 4 vCPU k3s machine that ran everything,
with 10 requests a second through the website's servers. `make login-cluster-drill`, `release.sh`, `backup.sh`

| test during payments | requests | succeeded on the first try | payments lost |
|---|---:|---:|---:|
| Upgrade from the version without credentials, which restarts the only database server | 3,222 | 97.6% | 0 of 968 |
| An ordinary release | 999 | 99.9% | 0 of 332 |
| Credentials valid for 40 seconds, Vault killed, all credentials of core revoked, core and edge-api released | 948 | 100% | 0 of 310 |
| Rollback to the version without credentials, and upgrade again | 2,245 | 100% | 0 of 665 |

`make login-drill`: a Ruby and a Python service, credentials valid for 12 seconds, a real CockroachDB and Vault on one machine.

| | failed |
|---|---|
| Credentials rotated, and Vault restarted | 0 of 4,761 transactions |
| Vault down for 24 seconds, twice the lifetime of the credentials | 0 of 3,589 on existing connections. 31 of 1,519 when they were replaced, the last 2.8 seconds after Vault was back |
| All credentials revoked at once | 4 of 992, all within 0.1 seconds |
| Account balances afterwards | unchanged to the cent |

### Autoscaling workers

500 sales a second for 30 seconds, by 40 shops whose servers take 0.15 seconds to respond, on one 4 vCPU Kubernetes machine that
ran everything, including the database and the simulated shop servers. One run of each. `make queue-drill` ([how it
works](architecture/0036-workers-follow-their-queues.md))

| 15,000 webhooks | one worker of each kind | with autoscaling |
|---|---|---|
| All delivered after | 119 s | **82 s** |
| 50% delivered within | 46 s | **30 s** |
| 95% delivered within | 82 s | **43 s** |
| Active senders | 1 | 2 after 16 s, 4 after 30 s, 6 after 49 s |
| Scaled back to one of each | | 278 s after the last webhook |
| Lost or duplicated | 0 | 0 |

One sender delivers about 135 a second, six together about 250. They share four CPU cores with the database, which used about 60%
of them, so more senders need a larger machine. In the first half minute the sales themselves load the database.

| failure | result |
|---|---|
| KEDA and a sender killed during the burst (`queue_drill.sh kill`) | All 15,000 were delivered. 17 were delivered twice, because the sender was killed before it recorded the delivery. The webhook documentation tells shops to expect duplicates |
| The same with a graceful shutdown of the sender, as Kubernetes does | All 15,000 were delivered, none twice |
| The first test again, with mesh encryption, 10,000 webhooks | All 10,000 were delivered |
| One shop's server never responds, with 4,000 webhooks queued for it (`queue_drill.sh hang`) | One more sender was added, not six |
| KEDA cannot read a queue | The number of workers stays the same, and an alert fires |

### Region failover

One database in three regions, with a replica of core in each ([0035](architecture/0035-losing-a-region-loses-nothing.md)). **The
regions, the latency between them and the failures are simulated**, all on one cloud machine with 4 CPU cores: round trips of 8,
17 and 26 ms, as measured between Singapore, Kuala Lumpur and Jakarta. 20 payments and transfers a second for a minute. After 10
seconds a region goes down, and 30 seconds later it comes back. `make regions regions-drill`, 2026-12-31

| region lost | longest gap without confirmed payments | requests over 1 s | maximum latency | retried | confirmed, and in the ledger exactly once |
|---|---|---|---|---|---|
| Jakarta, the third region | 0.3 s | none | 0.3 s | 0 | 1,178 of 1,178 |
| Kuala Lumpur, the secondary region | 0.3 s | none | 0.3 s | 0 | 1,178 of 1,178 |
| **Singapore, the primary region** | **6.3 s** | 137 | 10.4 s | 116 | 1,178 of 1,178 |
| Singapore isolated from the other regions, but not from its customers | 3.9 s | 125 | 5.4 s | 125 | 1,178 of 1,178 |
| Singapore and Kuala Lumpur at once | 36.2 s: until 6 s after they were back | 586 | 42.4 s | 666 | 1,178 of 1,178 |

Without Singapore a payment took 91 ms (median) instead of 56 ms, because Kuala Lumpur then replicates to Jakarta. In ten runs of
losing Singapore the gap without confirmed payments was 3.4 to 7.9 seconds. "Retried" means the same request with the same
idempotency key sent to another region, as an app would do.

Cost during normal operation, compared with the same servers without the added latency (`make regions-speed`, median of three
alternating rounds): 55 instead of 47 ms with one client, and 134 instead of 160 payments a second with 32 clients.

`/demo/region` replays a later run for each region, on the same kind of machine: 5.5 seconds for Singapore, the median of three
(4.3 to 6.8), and 0.3 and 0.4 for Jakarta and Kuala Lumpur. All five confirmed 1,178 of 1,178.
`test/regions/run.sh lose REPORT.json` writes the timings next to the report.

Random region, network and clock faults, 27 in four runs, with a checker for every response: 3,187 confirmed, none lost,
duplicated or incorrect ([more](correctness.md#fault-injection-testing)).

Faults found and fixed: a recovered region received traffic before its leaseholders returned, so each payment took half a second;
a frozen replica of core blocked others for as long as it was frozen, now 5 seconds at most; in one run of losing Singapore,
Jakarta took the lead instead of Kuala Lumpur, and payments took 450 ms until the database corrected it, which now takes at most
20 seconds instead of 10 minutes; and core stayed down when its whole region started at once and the database was not ready yet.

### Releases

On the same cluster and at the same request rate, `test/recovery/release_drill.sh` releases a new version, including its database
migrations, and then rolls it back. The first run released a whole day of work at once: 14 database migrations, from invoices to
savings pots.

| release and rollback | failed first tries | 99th percentile | payments lost |
|---|---|---|---|
| All services restarted at once, as `release.sh` did | 69 of 12,525 | 4.3 s | 0 of 3,768 |
| One service at a time, as it does now; two runs | 1 of 13,931 | 0.3 and 0.8 s | 0 of 4,133 |

The migrations themselves had no impact: no request failed in the first 70 seconds, when most of them ran, and the 99th percentile
was under 0.3 seconds. With one replica of each service, restarting core and edge_api under load failed 51 of 1,622 requests at
first and none now, and rolling back to the previous version failed none of 1,043.

A migration that would break the live version, or that cannot be repeated after an interruption, is rejected before it is merged
(`make check-migrations`, `db/README.md`).

### Canary releases

With `components/canary` on a small Kubernetes cluster in the Istio mesh (one machine with 4 CPU cores, 30 requests a second of
normal traffic), `test/recovery/canary_drill.sh` releases deliberately broken versions. Every one was stopped automatically, and
every time all traffic returned to the old version.

| fault in the new version | stopped after | maximum traffic share | failed first tries | payments lost |
|---|---|---|---|---|
| core responds 0.3 s slower | 44 s | 5% of the calls | 0 of 7,160 | 0 |
| core crashes after half a minute | 44 s | 5% | 0 of 7,160 | 0 |
| core refuses 1 in 4 valid payments without an error | 1 min 43 s | 5% | 10 of 5,913 | 0 |
| core fails 1 in 10 payments | 75 s | 5% | 8 of 12,525 | 0 |
| core never starts | 5 min | none | 0 of 11,916 | 0 |
| edge_api fails 1 in 5 new orders from shops | 3 min | 5% | 16 of 8,898 | 0 |
| the website is missing three script files | under 20 s | none | 0 of 712 | |

The first four were run with the current rules. The other three were run before the last correction of the measurement.

A good version was released automatically in 20 minutes while other components were killed: Argo Rollouts at 5%, Prometheus at
25%, both waypoint proxies at 50%, and the only replica of core while edge_api was at 5%. Of 37,107 requests 113 had to be
retried, 91 when the proxies were killed and 22 when core was. None of 11,179 confirmed transactions was lost, and no other
request failed.

False positives were simulated with `test/recovery/canary_odds.py`, with 30 operations checked every 15 seconds on eight metrics:
none of 8,000 good releases was stopped, 3 of 16,000 in which an outage affected both versions, and every bad one.

Not detected: a fault that affects less than one percentage point of the calls, or an operation called fewer than five times in
ten minutes.

| overload | before | now |
|---|---|---|
| Twice the machine's capacity (300 a second), for 10 seconds; 20 seconds in the earlier run | No request was rejected, and all waited up to 20 seconds, even after the overload ended | Every request gets a response within 0.9 seconds. About half are told to retry, and normal latency returns after 5 to 10 seconds |
| One shop with 80% of all sales | not measured | No effect: 99% within 61 ms |

### Full-system failure test

All components above that fit on one machine, enabled at the same time on a small Kubernetes cluster (`overlays/k3s-everything`: 4
vCPU, 16 GB): the mesh, expiring database credentials, canary releases, KEDA, ClickHouse, Flink, the data lake, the sealed log and
the dashboards. The test started with a new database and covered everything from a release to the final check.

<picture><source media="(prefers-color-scheme: dark)" srcset="images/everything-dark.svg"><img src="images/everything-light.svg" width="100%" alt="Fault injection with every component on one 4-core Kubernetes machine. While customers paid, every component was killed without warning, one every 25 seconds: core, edge_api, Redis, Kafka, ClickHouse, the schema registry, the data lake and its storage, Flink, Temporal and its database, Vault, the monitoring, a proxy, the mesh, KEDA, Argo, the workers and CockroachDB. In two runs all 7,810 requests each were answered, 97.6 and 96.1 percent of them on the first try, and none of 2,329 confirmed transactions was lost. Afterwards the ledger, the sealed log and the data lake agreed. Cells, regions, shadow testing, the ledger engine and the replicated setup were not included."></picture>

**Capacity.** With everything enabled, this machine serves about 20 requests a second of normal traffic. At 30 it rejects page
requests, never payments. That cannot be compared with [the 150 a second](#maximum-load) below, which was measured without these
components and in another setup.

**Not included.** Cells, regions, shadow testing, the ledger engine and the replicated setup (`make copies`) have never been
enabled together with the rest. Nothing here ran on a production server or on several machines.

| what was done | what happened |
|---|---|
| `test/recovery/canary_drill.sh` with a core that refuses 1 in 4 valid payments, 30 requests a second | Stopped automatically 1 min 48 s after it first received 5% of the calls. 0 of 2,123 confirmed transactions lost. That rate overloads the machine with everything enabled: 1,836 of 7,160 first tries, all of them page requests, were told to retry, and 5 had not succeeded after 2 minutes |
| The same with a good version, 20 requests a second | Fully released after 26 minutes. 29,653 requests: 883 had to be retried (page requests rejected while the lake loaded), and all succeeded. **0 of 8,954** confirmed transactions lost |
| `make everything-drill`, 15 requests a second: 19 injected failures, one every 25 seconds. Killed in turn: core, edge_api, Redis, Kafka, ClickHouse, the schema registry, the lake and its storage, Flink, Temporal and its database, Vault, the monitoring, a proxy and the mesh itself, KEDA and Argo, the workers, CockroachDB; then core's credentials were revoked and a changefeed cancelled | 7,810 requests in each of two runs: 97.6% and 96.1% succeeded on the first try, **all were answered**, and 0 of 2,329 confirmed transactions were lost. Every component recovered automatically |
| The same, with one failure every 15 seconds and 10 requests a second, while four shops sell and read their reports | 3,066 requests, 97% on the first try, all answered, 0 of 924 confirmed transactions lost. 1,013 reports during 1,545 sales contained exactly the confirmed sales, 12 of them from the ledger while ClickHouse was down |
| `make mesh-drill` right after | 2,226 connections tried, every one allowed or refused according to the policy. No unencrypted traffic |
| Ledger check afterwards | Every journal and the total sum to zero, every balance matches its lines, no unexplained money in transit, every journal sealed, and the lake identical to the database in all 260,299 rows |

Cells and regions need separate databases, so they ran on the same kind of machine afterwards, one at a time, never together with
the rest:

| what was done | what happened |
|---|---|
| `make cells-break`, three times | All of the roughly 1,520 payments in each run correct in the ledger. Payments in the other cells: 850 of 850 on the first try in two runs. In the third run, 4 of 850 had to be retried just after a frozen cell resumed |
| `make cells-busy` | Two shops moved out of the busy cell automatically, paused for 0.8 and 0.9 s. Ledger correct |
| `make regions-drill` | 1,178 of 1,178 confirmed and in the ledger exactly once in all five scenarios. The gap without confirmed payments was 3.4 s without Singapore, 4.4 s when it was isolated, 35.5 s with two regions down, and 0.3 s without one of the others |

**Faults found and fixed.** With the mesh enabled, Prometheus could not reach Argo Rollouts, so two alerts fired on a healthy
cluster. Tempo was not configured with its memory limit and was killed when it wrote a block under load. The queue drill could not
create its shops since the move to Vault credentials. On a new database, refunds of different payments blocked each other, and 53
of them had to be retried. In three more rounds with the fix none did.

### Maximum load

Normal traffic, in which three of ten requests are payments or transfers, at increasing request rates. `make ramp`

| requests a second | succeeded within a second, first try | payments and transfers only | rejected, retry later | failed |
|---|---|---|---|---|
| 120 | 100% | 100% | 0 | 0 |
| **150, the maximum sustained load** | 99.2% | 100% | under 1% | 0 |
| 200 | 65.7% | **100%** (52% before) | the rest, all of them page views and opening checkouts | 0 |
| 300 | 39.4% | **80.2%** (30% before) | the rest | 0 |

Measured without the mesh, Vault, Flink, the lake and the dashboards. With everything enabled the same machine sustains about 20
([above](#full-system-failure-test)).

The bottleneck is the CPU, most of it used by the database. Above the limit jwallet maintains its throughput and sheds load by
priority: page views first, then opening a checkout, and payments last. The website and the app retry automatically for up to 6
seconds. Two alerts report load shedding.

## Database restore

`make restore-drill` destroys the database under load, restores the backups on an empty server, and compares every journal,
posting and balance with the state of the lost server at the last backup.

| | target | measured |
|---|---|---|
| Time to a restored database | 15 minutes | 11 seconds for 36,000 journals (72 MB), 19 seconds for 90,000 (178 MB). It grows with the data |
| Data lost when a service or the database process crashes | none | none |
| Data lost when the disk is lost | at most 15 minutes, the time between backups | only the data written after the last backup |

## Not yet measured

| target | requirement |
|---|---|
| 99.9% of requests succeed over a month ([service targets](runbooks/service-targets.md)) | A month of real traffic on a real deployment. The alerts for it are in place |
| All of [Multiple replicas](#multiple-replicas), on separate machines | Three machines, and a free CockroachDB licence key. Everything above ran on one machine, so the loss of a whole machine, with one replica of each component, is not measured |
| Losing a real region | Servers in three real regions. Real networks lose packets and slow down before they fail, and a real load balancer has its own detection time |
| Kafka, Redis and Temporal survive the loss of a machine | There is one instance of each. While one restarts, payments continue, and notifications and payouts wait |
| Latency from a phone in another country | Measurements from that country. These figures exclude internet latency |
| Hundreds of requests a second | More than one machine. This one does about 150 a second, and CockroachDB uses most of it |
