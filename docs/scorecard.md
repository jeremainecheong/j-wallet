# Scorecard: speed, accuracy and uptime

Measured 2026-12-29 on one cloud machine (4 vCPU, 16 GB) that ran everything at once: the load, every service, and a
single CockroachDB node. Every number has a command that repeats it. What one machine cannot show is listed as a
target, not as a result.

## In short

These results come from several test runs, some of them later than the date above. The sections below say how each was measured.

| We tried | What happened |
| --- | --- |
| Killing `core` with 30 requests a second going through | No customer noticed. 0 confirmed payments lost |
| Killing every part in turn with everything switched on, twice | All 7,810 requests answered each time, 97.6% and 96.1% at the first try. 0 of 2,329 confirmed money moves lost |
| Killing the only database server | Customers waited 4.5 seconds. 0 confirmed payments lost |
| Killing, freezing and cutting off servers 65 times in 10 minutes, with their clocks set wrong | 5,525 confirmed payments, transfers and refunds. 0 lost, doubled or out of order |
| Losing the leading one of three simulated regions while customers pay | No payments for 6.3 seconds, then the next region took over. 0 of 1,178 lost |
| Secretly changing old ledger entries, in 10 ways | The [signed log](architecture/the-books.md) revealed every one |
| Moving a busy shop to another database, 8 times | 0 of 3,938 requests failed. The shop was closed for at most 0.44 seconds each time |
| Breaking the fast way of paying on purpose, with 200 buyers waiting | It switched itself off in 0.15 seconds. 16 buyers had to try again. All 200 paid, and none paid twice |
| Hiding 22 mistakes in a new version, one at a time | [Trying it on real requests first](architecture/0031-a-new-version-must-give-the-same-answers.md) found every one before release |
| Twice the traffic one machine can carry | Payments go first. Everyone else is told to try again within 0.9 seconds |
| Random payments, refunds and lost answers against a second set of books | Both sets agree to the cent |
| 44 million payments and 202 million ledger lines | Paying takes 112 ms, inside its target. Some pages of the very largest shop miss theirs |

## Speed

Half of requests are faster than the median, and 1 in 100 is slower than the 99% figure. `make perf`, with
8 people asking at once and never pausing.

| what people wait for | target: median / 99% | measured: median / 99% |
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
| The till: ringing up a sale | 95 / 200 ms | 68 / 108 ms |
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
| What a till took since it was closed | 200 / 400 ms | 66 / 148 ms |
| A month of staff hours, sales and tips | 180 / 380 ms | 54 / 92 ms |
| A shop's customers | 135 / 340 ms | 65 / 171 ms |
| Finding a customer | 135 / 300 ms | 67 / 110 ms |
| Payment made to shop's server told | 500 / 2,000 ms | 158 / 297 ms |

These were timed with nothing else running on the machine. A busy one shows up to twice as much: paying out instantly
took 156 and 210 ms in two runs on the version with gift cards, 264 ms with every background service at work beside
it, and 1.5 seconds while Temporal was down.

The payout page missed its target at first (445 ms). It read the whole ledger to find one payout's lines, so it would
have become slower with every payment anyone made. It now reads only its own lines. The daily release of money to
shops and the lookup of a card payment by its Stripe reference had the same fault, also fixed.

Everyday traffic, 30 requests a second for 30 minutes (`make soak`): 53,655 requests, none failed.
Median 24 ms, 99% within 71 ms, 99.9% within 116 ms, slowest 206 ms. The last minutes were no slower than the first.
Open files and threads did not grow. Core's memory rose from 140 to 154 MB; under heavier load afterwards it levelled
off at 170 MB, so we see no leak.

### The most payments a second

Measured 2026-12-30 on the same kind of machine, the load, core and the database together, without edge_api. Buyers pay orders
that are ready, at 200 shops, each asking again as soon as they have their answer. Old and new ran against the same database and took
turns; these are the middle results of three rounds. The new one had two copies of core, where a second copy did not help the
old one. After each run every balance was counted again. `jwallet-loadgen run --scenarios ready-orders`, `test/load/README.md`

| | before | [payments sharing a transaction](architecture/0024-payments-that-arrive-together-share-a-transaction.md) |
|---|---|---|
| 32 people, one core | 126 a second, 225 / 625 ms | 297 a second, 105 / 208 ms |
| 200 before, 300 now | 129 a second, 1,145 / 5,572 ms | 638 a second, 431 / 1,490 ms |
| Making and paying the order, one shop, 32 people | 79 a second, 230 / 495 ms | 241 a second, 90 / 141 ms |
| Sending money, 32 people (not changed) | 177 a second | 173 a second |

**A second step, the same evening.** Fewer index entries for each payment, the ledger's lines kept beside their journal, and statements the
database plans once ([the decision](architecture/0024-payments-that-arrive-together-share-a-transaction.md#the-second-step)). All three
versions took turns again, on copies of the same data, with 300 people paying and more memory for the database than above, so compare
within this table only:

| | first version | payments sharing a transaction | and the second step |
|---|---|---|---|
| Payments a second in three rounds | 95, 108, 128 | 618, 681, 731 | 723, 754, 929 |
| Waiting in the middle round, median / 99% | 2,052 / 8,267 ms | 427 / 689 ms | 391 / 590 ms |

**Missed: the target was ten times as many.** It is 7 times. All processors are busy then, most of them with the database's work, which
is now about 2.8 ms of processor time for a payment. These numbers are for core alone, small books and new customers. Over HTTP the highest load is set by the mix of pages and
payments, below.

**With years of business in the books it is less.** On 31 December 2026 the same machine had 22 million payments and 102 million ledger lines
(the full set below did not fit beside everything else), and 300 of those customers at a time paid at the shops they went to before. Before and after
[three changes for large books](architecture/0024-payments-that-arrive-together-share-a-transaction.md#the-third-step-years-of-business-in-the-books), in turns. `test/load/regulars.py`

| payments a second, three rounds | before | after |
|---|---|---|
| 102 million ledger lines | 264, 282, 290 | 445, 447, 471 |
| median / 99% in the middle round | 1,018 / 1,485 ms | 644 / 1,001 ms |
| The same with 1 million payments in the books, the last two rounds (in the first the database had just started) | 503, 583 | 574, 612 |

**A fourth step, 1 January 2027.** [The profiler](architecture/0034-we-can-see-which-code-is-busy.md) showed that more than half of core's work for a payment was
the fraud check, which now reads only what it needs. Small books, 300 people paying, five rounds in turns. The machine was slower than on the
30th, so compare within this table only:

| | before | after |
|---|---|---|
| Payments a second in five rounds | 637, 640, 641, 643, 654 | 686, 687, 734, 794, 810 |
| Median / 99% in the middle round | 462 / 1,455 ms | 386 / 993 ms |
| Processor time for one payment, core / database | 1.45 / 3.10 ms | 1.14 / 2.43 ms |

## With years of business in the books

The speeds above are of a small database. These are with two years of business in it, 30 December 2026: 2.2 million customers,
20,000 shops, 44 million payments, 3.3 million transfers and **202,246,298 ledger lines**. The hundreds of millions are the
ledger's lines, not payments: a payment writes three of them, and top-ups, releases and payouts write the rest. The books are invented, but
shaped like real ones: shops of different trades with their own prices, hours and seasons, regulars, refunds, disputes and stamp cards.
The biggest shop has 2.2 million sales, and the shop pages below are that shop's. `jwallet-loadgen history`, `test/load/README.md`

One machine with 4 processors and 16 GB ran the database, the services and the load. This is the third of three rounds, so what is asked for often was in memory.

| what people wait for, 8 asking at once | target: median / 99% | measured: median / 99% |
|---|---|---|
| The wallet home screen | 90 / 250 ms | 73 / 112 ms |
| Paying from the wallet | 160 / 350 ms | 112 / 211 ms |
| Sending money | 120 / 300 ms | 107 / 247 ms |
| Opening a checkout link; a shop creating an order | 50 / 120; 65 / 160 ms | 48 / 77; 23 / 37 ms |
| Paying out instantly; the till: the customer pays | 250 / 600; 240 / 500 ms | 164 / 391; 141 / 213 ms |
| A shop's list of 100 sales; its balance | 85 / 180; 32 / 90 ms | 48 / 80; 18 / 31 ms |
| Finding one of the biggest shop's 361,594 customers | 135 / 300 ms | 54 / 97 ms |
| Everything else around the till, the online store and subscriptions | as above | all within their targets |
| The biggest shop's customers | 135 / 340 ms | 61 / **1,627 ms**. Once a minute one reader waits while the figures are made again. The very first time, with 8 at once, it took 6.3 s |
| Its rewards desk | 120 / 250 ms | 104 / **412 ms** |
| Its payouts, 100 of them | 25 / 60 ms | **46 / 86 ms** |
| One payout of 10,728 lines | 350 / 800 ms for 1,000 sales | **355** / 781 ms. The first look at it took 5.4 s; its summary is then kept |
| A month's sales report beside the month before | 800 / 1,700 ms | **3,172 / 4,244 ms**, about 440 ms alone. The last hour and half a day of the other month are added up while they wait. Since then [ClickHouse](#reports-from-clickhouse) adds it up |
| Searching the longest history a buyer can look through | 450 / 650 ms | **1,207 / 1,552 ms**, about 450 ms alone. It looks through 2,000 payments and never more |
| Spending by month, for somebody with 5,509 purchases in half a year | 115 / 280 ms | **598 / 1,215 ms**, about 170 ms alone and 45 ms for other customers |

26 of the 33 pages and actions are inside their targets, all of those that take or send money among them. The 7 that are not
belong to one very big shop or one very busy person. In the round right after a restart, the slowest 1% of wallet home screens took 520 ms, because nothing was in memory yet.

Not timed here: telling a shop's server about a payment.

| work nobody waits for | measured |
|---|---|
| Filling the books, with the database's own statistics | 89 minutes, 48 GB on disk |
| Adding up every balance and every journal | 6 minutes 47 seconds. All of them match to the cent, and did again after three rounds of the payments above |
| The daily release of money, to the 14,624 shops that had some coming | 13 minutes 27 seconds |
| Two years of reports for the biggest shop, once | 9 minutes |
| Its customer list, from 2.2 million sales, once | 42 minutes, with other tests running beside it |

Reports and customer lists were made for the shops that were timed, not for all 20,000, which would not have fitted on this disk.

What had to be fixed at this size:

- **A report job that gave up.** A transaction that had read tens of thousands of lines was started over whenever anybody wrote near one of them, five
  times, and then failed. It now reads first, a moment in the past, and saves in a short transaction.
- **The ledger's size.** A line's id now follows from its journal's id, so that it takes almost no room of its own: 28% less disk for the ledger, in the product too.
- **Pages that counted everything each time:** the customers of a big shop, a payout's summary, the hours of today that are over, and a shop's
  whole month just to show its rates.
- **Customers opened for the first time by several people at once** all counted the same 2 million visits and all failed. Now one counts and the others wait for it.

An earlier set of 20 million payments found pages and jobs that read a whole table, a new shop's first payments failing, and people who join the same plan
at the same moment being turned away. `make check-queries` has since refused a query that reads a whole table before it is merged.

Then 99,245 payments at 200 shops and 423,674 transfers went through on top of that earlier set, in 80 minutes and both at
once (`jwallet-loadgen run --scenarios many-shops`). None failed, 43,971 more transfers were declined because the
wallet was short, as they should be, and every wallet and every shop held to the cent what the
requests added up to, and so did the 20 million payments that were there before. This was not repeated on the larger set.

### Reports from ClickHouse

31 December 2026, the same kind of machine with a smaller set of invented books, because ClickHouse needed room beside them: 30 million payments and
139,179,576 ledger lines. The biggest shop has 1.5 million sales. Its month's report beside the month before, over HTTP, after 600 sales in the last hour. The two ways took turns,
twice each, on the same database ([how it works](architecture/0032-reports-from-clickhouse.md)):

| median / 95% | from stored days in CockroachDB | from ClickHouse |
|---|---|---|
| One person asking | 244, 243 / 276, 355 ms | 89, 77 / 119, 137 ms |
| 8 at once | 783, 795 / 1,198, 1,101 ms | 395, 389 / 597, 560 ms |

These are not the books of the table above, so do not hold 390 ms against its 3,172. What makes the old way slow is the last hour, which it adds up while somebody waits.
The same report inside core, timed once each way:

| | from stored days | from ClickHouse |
|---|---|---|
| A month, after an ordinary hour | 365 ms | 76 ms |
| A month, after 8,100 sales in the last hour | 941 ms | 157 ms |
| A year, after an ordinary hour | 213 ms | 208 ms |
| Two years, after an ordinary hour | **304 ms** | 363 ms |

So it is no gain for long periods of finished days, which were already added up.

- **The figures are the same.** Five periods, up to all 1,507,750 sales, were asked of both and compared field by field, to the cent.
- **Payments hardly notice.** 1,500 payments at that one shop, with the feed and without it, in turns: 143 and 136 a second with, 146 and 140 without. The
  changefeed ran all the time, so its own cost is not in this.
- **How far behind it is:** 5 to 8 seconds here. The report is not, because the ledger is asked for the rest.
- **Size:** 135 MB for the shop's 1.5 million sales and those of 182 other shops. ClickHouse used 825 MB of memory.
- **Filling it:** 6 and a half minutes for that shop. All 14,000 shops were not loaded: at that speed it would take hours, and
  each shop's reports come from the stored days until it is there.

What had to be fixed at this size: shops were loaded at the database's lowest priority, which on a busy machine got through one small shop every
two seconds. Those whose reports are read now go at the usual priority, about five times faster. A report asked ClickHouse five questions in a row, and now asks four
smaller ones at once. Months that are over are kept as one piece, which halved the time for two years.

### The data lake

1 January 2027, one cloud machine with 4 processors that also ran the database: 20 million invented payments with 37 million journals and 94,270,504 ledger
lines, 173,681,300 rows in all ([how it works](architecture/0040-a-lake-for-all-of-history.md)). Spark had 1 GB for itself, its container used up to 2.7 GB.

| | measured |
|---|---|
| The first load, from nothing | About 23 minutes: 10 min 39 s to read it from the database at the lowest priority, about 10 for Spark to sort and save it, 1 min 46 s to add up all the books. It was not one smooth run: once Spark ran out of memory, which is fixed, and once the disk was full. Both times it went on where it was |
| Its size | 7.8 GB, where CockroachDB counts 39.6 GB for the same tables and their indexes |
| A load after that, every five minutes | 2 s when nothing happened, 11 s with 28 payments, 37 s with 684 (9,581 rows in all nine tables) |
| Every row compared with the database | 18 and a half minutes, at the lowest priority and beside other tests. 0 differences |
| What every kind of account held on 30 June 2025, from 19.8 million lines | 25 s. The same to the cent as the database says |
| Of the 4.5 million times somebody first paid a shop, how many came back within 30, 60 and 90 days | 2 minutes |

**What people who pay notice of a first load.** 20 requests a second, a mix of payments and pages, with the reading of the ledger lines stopped and started again every 20 seconds:

| median / 95% / 99% | while it reads | while it does not |
|---|---|---|
| Everything | 27 / 49 / 94 ms | 26 / 42 / 52 ms |
| Paying | 38 / 79 / 94 ms | 36 / 46 / 54 ms |

1,421 requests, and none failed.

**The database can answer these too.** It took 22 s for the books of that day, and 4 min 41 s for the customers who came back. On this one machine the lake is no quicker. What it gains is that
nobody who pays shares a machine with such a question, and that the past stays when the database one day forgets it.

What had to be fixed at this size, each found by running it:

- Changefeeds that sent the history themselves used up the memory that the database has for all queries.
- Spark needed scratch disk twice the size of a table, and more memory than it had. It now saves 1 GB at a time and frees what it has saved.
- Adding up the books went through the lines four times, and now goes twice.

**What one machine proves, and what it does not.** It proves that the money is right, and that each page reads only
what it needs, because that does not depend on the machine. It cannot show more than about 200 transfers a second,
since the load, the services and the database share 4 processors, or the loss of a real machine. For that jwallet
needs three database machines with 8 processors each, two or three for the services and one or two to make the load:
about $2 to $2.50 an hour at list prices (AWS, us-east-1, December 2026) plus disks, so $10 to $20 for an afternoon.
Nothing was rented.

## Our own ledger engine

[A program that does nothing but keep a ledger](architecture/0029-a-ledger-engine-of-our-own.md), against the ledger part of core and CockroachDB (`Ledger.book`: journals, lines
and balances, no orders, events or fraud checks). Same machine, 31 December 2026: 4 processors shared by the engine or the database and by whoever makes the load. A payment is one journal of three lines, from one of 10,000 buyers to one of 200 shops and our fee,
and counts once it is on disk. All took turns for three rounds of about 6 seconds; the table shows the middle one, with the lowest and highest behind it. After every run all balances were
added up again: none was wrong. `make engine-bench`, `test/load/ledger_only.rb`

| payments recorded a second | 300 payments at a time | waiting, median / 99% | 4,000 to 8,000 at a time | waiting, median / 99% |
|---|---|---|---|---|
| CockroachDB, through core's ledger | 3,770 (3,074 to 4,065) | 76 / 153 ms | 4,706 (3,623 to 4,867) | not measured |
| **The engine, with a second copy** (1 January 2027) | **38,990** (38,564 to 40,998) | 7.5 / 13.3 ms | **229,544** (221,395 to 239,526) | 28.2 / 110.9 ms |
| The same rounds without the copy | 55,534 (54,192 to 56,003) | 5.0 / 12.2 ms | 246,163 (231,011 to 250,058) | 27.6 / 52.1 ms |
| Without a copy, usual Python 3.14 | 14,860 (14,274 to 15,626) | 19.7 / 33.4 ms | 137,003 (135,679 to 153,345) | not measured |
| Without a copy, free-threaded Python 3.14t | 50,526 (38,586 to 51,077) | 5.5 / 14.4 ms | 230,110 (197,946 to 262,629) | 29.8 / 66.9 ms |

**So about 10 times as many with 300 people paying at once,** and 49 times when payments arrive in lists of a thousand. With the second copy, the default, a payment counts only once
both logs have it on disk, so [no confirmed payment is lost](correctness.md#the-ledger-engine-in-simulated-worlds) when one of the two goes bad. Without it the engine is 13 times as fast as the database, but the newest payment is on one disk only. The two rows of 1 January were measured
in turns, about a day after the others, on the same kind of machine, which was some 10% faster that day. A machine's speed also
changes by itself: three more rounds with the copy, an hour later, gave 45,796 to 47,655. We quote the lower ones. For the engine the 300 are connections that send one
payment and wait for the answer; for the database they are 4 transactions of 75, without the network, which suits it better. The best the database ever did here, freshly
warmed up, was 5,899 a second; against that the lists are 39 times. Threads that really run at the same time are worth 3.4 times with 300 people, 1.7 times with lists.

**jwallet would not become 10 times faster with it.** Recording the money is one part of a payment. A whole one, with its order, event, key and fraud check, is
[754 a second](#the-most-payments-a-second), and those parts would still be there.

| test | result |
|---|---|
| Half a minute without a pause, in lists, without a copy | 234,267 a second, waiting 27 / 77 ms, 274 ms for 99.9%. 7 million journals, 1.3 GB in memory |
| Starting again after that | 15 s |
| Killed 32 times in 30 seconds, and its copier too, on a real disk (`make engine-drill`) | 755,341 journals. Every one that was confirmed was there, once, on both |
| The very last payment damaged, with nothing behind it | The copy noticed, and brought it back |
| The engine's folder gone | The copy took over, every balance was right |
| One bad block in its log | It refused to start, got the record back from the copy, and every balance was right |
| Beside the real ledger, while core's own ledger tests ran against it and the engine and the program that compares them were both killed | 75,595 balances, all the same to the cent |
| One cent added to one of 157,325 balances by hand, in the database | Noticed at the next full comparison (every 10 minutes), with the account and both amounts |

**What the measuring found:** a pause of 20 seconds, which short runs had never shown. The engine wrote its shortcut for faster starts itself, and that kept the log waiting for its next file.
A separate program now does it from finished files.

**What it does not show.** A cloud machine's disk that says "safely written" in 0.07 ms has probably a cache with a battery behind it; on a slower disk everybody waits longer. Load and engine shared the
processors. Engine and copy shared one
machine and one disk: with two machines each record also waits for a trip over the network and back.

`/demo/race` plays back two runs of 1 January 2027, on the same kind of machine: how long each took to have 50,000 payments on disk, the engine with its second copy, which ran beside it.
The middle of three rounds was 13.5 s for CockroachDB (13.3 to 13.9) and 1.4 s for the engine (1.2 to 1.5), so 10 times as quick. `TIMES=FILE GROUP=75 LANES=4 SECONDS=18` before `ledger_only.rb`, and
`jwallet-engine bench --connections 300 --each 1 --times FILE` with `serve` and `copy` running.

## Moving a busy shop to another database

One shop with 20,000 old sales moves from one CockroachDB cluster to a separate one and back, four times, while customers pay it: 15 a
second there, 5 at the shop next door. Both clusters, two copies of core, the mover and the customers share the one machine, so the
times are those of a busy machine. The idea is [Stripe's](https://stripe.dev/blog/how-stripes-document-databases-supported-99.999-uptime-with-zero-downtime-data-migrations);
what we changed is in [0025](architecture/0025-a-shop-can-change-databases-while-it-sells.md). `make move-up move-drill move-kills`

| test (2026-12-30) | result |
|---|---|
| Requests that failed, or had to be sent again | **0 of 3,938**, among them 1,738 payments and 214 refunds |
| How long the shop was closed during a switch, 8 of them | 0.33 to 0.44 s. Most of it, 0.3 s, is the copy hearing that it has everything |
| Payments caught in a switch | 18. Median 0.54 s, longest 1.0 s |
| Paying at the shop before the move; while it lives elsewhere; back home. Median / 99% | 83 / 399 ms; **171 / 633 ms**; 63 / 415 ms |
| Paying at the shop next door | 64 / 342 ms |
| The first copy | 121,033 rows in 20 s, without a lock |
| The mover killed just before each of 5 steps, in both directions, and core killed 5 times | 3,704 payments and 466 refunds confirmed, **0 lost, doubled or wrong by a cent** |
| Until the shop was open again after such a kill | At most 1.8 s, and nobody had to do anything: the waiting payments undid the switch |
| Every order in which the steps can happen, also with movers that die or sleep through a switch. `proofs/check.py moving` | All 165,304 states are right. Three mistakes made on purpose are caught |

Paying at a shop that lives elsewhere takes two to three times as long, because the money crosses from one cluster to the other. In the
kill test 276 requests had to be sent again, all because the copy of core they were talking to was dead.

**What it found, all fixed:** a refund right after a sale was refused for good, because the copy it asked first had not heard of the sale; a
refund that went through was answered with "not found"; a copy that fell further and further behind under load; in the model, a mover
that slept through somebody else's switch and then wrote old figures over new ones; and refunds that queued for a minute on a database that had
just been filled. It still believed the table was empty, and read all of it for each refund. They now name the index and may not do that.

**What it does not show.** Only shops whose sales are orders paid from a wallet can move so far; everything else says so and stays. The
two clusters were single servers on one machine, so there was no distance between them and no lost server. It was one shop at a time, for
minutes and not days.

## Three cells, one of them in trouble

Three cells, each with a database that has one processor to itself, and its own core and mover, on the usual machine. Customers arrive at random and never
wait for each other, through one caller with 48 threads, as edge_api has. The ideas come from [AWS](https://docs.aws.amazon.com/wellarchitected/latest/reducing-scope-of-impact-with-cell-based-architecture/reducing-scope-of-impact-with-cell-based-architecture.html),
[Slack](https://slack.engineering/slacks-migration-to-a-cellular-architecture/) and [Google](https://www.usenix.org/conference/osdi16/technical-sessions/presentation/adya); what we made of them is in
[0037](architecture/0037-cells.md). `make cells-up cells-break cells-busy`

**One cell breaks three times**, 12 seconds each: everything in it is killed, then frozen, then only its database is frozen.

| test (2026-12-31) | result |
|---|---|
| Payments that needed nothing from it, and got their answer at the first try | **834 of 834** |
| How long those took before; while it was killed; frozen; its database frozen. Median / 99% | 47 / 181 ms; 51 / 325 ms; 44 / 136 ms; 42 / 396 ms |
| The same in the seconds after it was killed, while it started again and its customers returned | 63 / 1,340 ms |
| The longest wait of somebody who did need it | 20 s |
| All 1,527 payments and 78 refunds held against the books of the three cells | **0 lost, doubled or wrong by a cent** |

**One cell gets six times the customers**, 18 a second, which is about all its database can do. Wallets are spread over all cells.

| test (2026-12-31) | result |
|---|---|
| Until the first shop had left, by itself | 37 s, of which 20 s are patience |
| Shops that left, of 8 | 3, to two different cells. Each was closed for 0.55 to 0.64 s |
| How busy its database was at its worst, and on average afterwards | **91%, then 61%**, with the same number of customers |
| The other two before, and afterwards | 24% and 33%, then 40 to 65% |
| All 2,224 payments and 148 refunds held against the books | **0 lost, doubled or wrong by a cent** |

**What it found, all fixed:** a full cell sent its customers to ask in the others, which made those busy too; customers who wait for a frozen cell took
every thread of the caller; on an overloaded database a changefeed stands still, so the one shop that had to leave could not; a changefeed that
repeats itself could take a copy back in time for a moment, which the balance check before a switch saw and called off; and a cell that froze in the middle
of a payment to another kept rows locked there, so that 1 of 871 payments in the healthy cells waited for 8 seconds in one of four runs. The table is from
before that last fix; repeated after it, everybody in the healthy cells again got an answer at the first try.

**A harder version, which it does not pass:** the same with only one in three customers paying where their wallet is, so that two thirds of all payments go
between cells. While the cell was gone or frozen, 4 of 299 customers of the healthy cells had to ask a second time. After its database woke up for the last
time, everybody who had waited came back at once, and 37 of 98 had to. The books were right. `LOCAL=34 make cells-break`

**What it does not show.** While shops move out, the busy cell and its customers have a hard time: 4 in 100 of its payments were told to ask again, and 1 in
100 took over 3.5 s. In the other cells 5 of 301 had to ask again as well, because many of the rush's wallets are there. Three small databases on one machine have no distance between them,
and it was minutes, not days.

**How much it varies.** The table is one run, the one `/demo/cells` replays, and no longer the best guess of what you would get. Two more of that length on the final
version ended with the busy database at 70% and 87%: only two shops had left when the run was over, and up to 26 in 100 of the busy cell's customers had been asked to
try again. So we let one go on for four and a half minutes. Four shops left, the last after two and a half minutes, and the database came from 92% to 67% on
average. All 6,636 payments were right, and 4,590 of 4,830 at the busy cell's shops got their answer at the first try. `SETTLED=100 make cells-busy`

## Fraud checks

What they would do to six months of the demo's history (`ruby/core/bin/risk-replay --places` on its database), and to
attacks we made up, 20 of each kind.

| test | result |
|---|---|
| Honest payments, top-ups, transfers and payouts stopped or kept back | 0 of 3,163, so probably under 0.1%. The first run found 123: one rule was too hard on people who had once disputed a payment. A shorter history, where everybody is newer, then showed 3 of 939: new customers who sent a friend $50 to $75 of money just added by card, from a second browser. That rule now starts at $100, and that history has none (2 large sales to strangers there are kept back, as they should be). The price: a thief who sends under $100 at a time meets fewer rules. The demo's people are calmer than real ones, and the rule was changed on the same data, so expect more in real life |
| Card testing: from one browser, from a new place each time, through a new account | 91%, 74% and 89% of the stolen cards that worked were refused before the thief could learn it |
| A busy cafe, everybody on one Wi-Fi: 90 payments in an hour, one in ten declined, while one person there tries a new card every 15 seconds | From one browser: nobody else is stopped, and the thief is from the fifth card on. With the browser cleaned for every card: the counter still serves everybody, but newcomers paying on the shop's pages can be refused for up to an hour. Before, four declined cards stopped every newcomer on that Wi-Fi, at the counter too |
| Card testing from one network with a new browser each time; a shop testing cards on its own till | 80% and 78% refused, the first the same as before the change |
| A stolen account sends money to somebody new, or shops | All of it paused. Of large purchases 75% kept back |
| A stolen card added to a wallet and sent on; a new shop with invented sales | All of it paused |
| Many people tricked into paying one new account | 58%: the first five get through |
| One small purchase with a stolen card that works | 0%. Nothing about it looks odd. The bank's own checks and the dispute process cover this |
| Time added, one payment at a time | 9 ms at the median, 10 to 18 ms for the slowest 5% |
| The same with 8 people never pausing, two runs with and two without | Paying 100 to 102 ms without, 114 ms with. Sending money 88 to 96 ms without, 102 ms with. Both stay inside their targets |

### Fraud across payments

What Flink adds by looking across everybody's payments ([0028](architecture/0028-fraud-across-payments.md)). Measured 2027-01-01 on the same kind of machine.

| test | result |
|---|---|
| Flink's worker, its job manager and Kafka killed while payments go through and thieves hide among them. `make fraud-drill` | Two runs: 49 of 49 and 46 of 46 patterns found, nobody else accused. The last was known 16 and 19 s after the payments ended; a crash delays them and loses none |
| Thieves who spread out, 20 attacks of each kind (`ruby/core/bin/risk-replay --watch`), stopped by core alone and with Flink | A stolen card tried once at each of many shops: 0% and 90%, with no other guests paying at that time, so an easy case. Money passed along: 0% and 60%. Accounts emptied from one network, and card money gathered by one person or spread by one: 0% and 67%. The first steps always go through. The attacks above came out the same |
| Six months of the demo's history through the same patterns | Of 3,603 honest checks none was stopped. The one chain planted in it was found. The history has only 135 transfers, so this says little about transfers |
| From the last transfer of a chain until core knows, 40 times | 0.96 s at the median, 1.8 s for the slowest 5% |
| Catching up after a long break | 61,455 checks in 23 s, start of Flink included |
| 8 people never pausing, four runs with and four without, in turns | Paying from a balance 83 ms at the median, and 82 ms without. **Sending money 97 ms, and 85 ms without**: no step was added to a transfer, but Flink, Kafka and the changefeed share its 4 processors. The slowest 1% stayed under their limit of 300 ms in three of the four runs, and took 345 ms in the other |
| Memory | About 1.3 GB |

## Accuracy

Target: the ledger is never wrong, not by a cent.

| test | result |
|---|---|
| Random transfers, payments, racing refunds and holds, with lost answers, doubled requests and replays, compared with a second set of books kept apart. `make fuzz` | Agree to the cent. The last three runs made 1,698 payments, 1,665 transfers and 1,131 refunds |
| The same, while core is killed every 9 to 12 seconds or the database is killed | **Found a fault, now fixed.** A transfer could go through after its sender was told it was declined, if a copy of the request arrived late. The ledger balanced, but a buyer who sent it again would have paid twice. A refusal is now final |
| Does that test notice mistakes? Core was broken on purpose, twice | Both caught: half a cent rounded the wrong way, and a repeat run twice in 2% of cases |
| Payments and transfers confirmed to someone, then looked up in the database, across every run on this page | 28,759 confirmed, 0 missing |
| Databases, core, the network and clocks broken at random, 65 times in 10 minutes, while a judge compares what every client was told with the books. `make torture` | 5,525 confirmed, 31,812 refused: none lost, doubled, out of order or untrue. [What that proves](correctness.md) |
| The design of transfers, payments, refunds, payouts and card payments, in every order of events a small world allows. `make prove` | Holds, in up to 2,419,427 states. **Found a fault, now fixed**: a payout could be given back although Stripe had sent it, if our Stripe key stopped working at the wrong moment |
| A shop's report asked for right after a sale, while the feed, Kafka and ClickHouse are killed, the changefeed is cancelled and every table in ClickHouse is dropped. `make reports-drill` | 1,656 reports during 3,127 sales: every one had exactly the sales that were confirmed. Three mistakes put in on purpose were all caught. **Found a fault, now fixed**: a shop copied again while it was being emptied lost part of its copy, until the next check of the copy would have seen it |
| Do these two notice mistakes? | 18 of 18 in the models, 7 of 7 in the real core |

### Trying a new version first

Before a release, the new core and the running one are asked the same things on private copies of the database, and every answer and every
table is compared ([decision 0031](architecture/0031-a-new-version-must-give-the-same-answers.md)). Measured 2026-12-31 with made-up customers
on the machine described above.

| | |
|---|---|
| The running version against the same code (`deploy/shadow/try.sh`) | 3,868 answers of 79 kinds, 1,872 of them to calls that change something. **None differed**, nor did any table or balance |
| How often the running version gave its customer's own answer again on the copy | 98.5% |
| 22 new versions with one mistake each (`make shadow-mistakes`, 60 seconds of replay) | **All 22 noticed** |
| What recording costs core | 7.5 µs a request while a trial reads, under 1 µs otherwise. Payments a second at the most the machine can do, 4 runs each, taking turns: 368 with it, 377 without, which is less than the runs differ among themselves (341 to 400) |

The mistakes, what gave each away, and after how many answers. "All" means that it only showed at the end.

| the new version | what differed | answers |
|---|---|---|
| Rounds the fee down | a payment's fee, 67 became 66 cents | 51 |
| Books the fee as another kind of income | the books: the balance of a jwallet account | all |
| Announces no payments that share a transaction | the books: events are missing | all |
| Leaves the fee out of the event | the books: what the events say | all |
| Renames an error code | `insufficient_funds` became `insufficient_balance` | 9 |
| Lists the orders of all shops to one shop | another shop's order in the list | 513 |
| Says there is another page after the last | the link to the next page | 1,540 |
| Lets a wallet go below zero | a payment that was refused went through | 98 |
| Forgets refunds that are done when it adds up what is left | what can still be refunded | 389 |
| Takes a used key for another payment | a request that was refused got an answer | 59 |
| Does not write down a no | the books: a request is missing | all |
| Lists the oldest sales first | the order of the list | 1,134 |
| Lets somebody send money to themselves | another refusal | 1,078 |
| Reads the whole table to find one order | 22.7 became 366 ms | all |
| Rounds a discount up | an order's price, 1,065 became 1,064 cents | 100 |
| Shows a balance that is a second old | a subscription that could not be paid | 65 |
| Closes a sale at the till after 10 minutes, not 15 | when the sale runs out | 125 |
| Asks for one more stamp on a card | the reward earned, 200 became 0 cents | 379 |
| Mixes up the answers of payments made together | somebody else's fee | 231 |
| Never gives back a reward on a refund | a refund that failed | 600 |
| Migration: a new column without a default | the migration fails on real rows | none needed |
| Migration: changes the rate of every shop | a payment's fee, 93 became 94 cents | 230 |

It was not so at first. The first round noticed 18, and two of those for a wrong reason. Three had been missed because nobody in the
made-up traffic did what they break: read a full list, collect stamps, or pay at the same moment as others. One needed a reward to be spent and
the order returned. That is the limit of the method: **a trial only finds what somebody does while it runs.** We also found three
false alarms, all about the order in which the copies did things, and fixed them.

**It has found a real fault already**, in the version that was running: a customer's list of shops was sorted by whole seconds, so two shops
visited in the same second could swap places from one look to the next. Fixed, and the version after it gave 3,129 equal answers of 3,129.

### Changing the past

What if it is not a fault, but somebody? `make tamper-drill` starts a database of its own, writes and seals 3,000 payments with the real
processes, and then attacks them with full rights on the database. Three readers look afterwards: ordinary bookkeeping (does every entry add up
to zero?), the nightly check of the [sealed log](architecture/0023-the-books-are-sealed.md), and a customer who checked a payment before the
attack and does so again. The drill fails if anybody misses what they should see, or sees what is not there.

| what somebody with full access does | ordinary bookkeeping | the nightly check | that customer's device |
|---|---|---|---|
| Nothing at all | quiet | quiet | quiet |
| Adds a cent on one side of a payment | **notices** | **notices** | **notices** |
| Doubles a payment on both sides | does not | **notices** | **notices** |
| Moves a payment back by one second | does not | **notices** | **notices** |
| Sends the money to another account | does not | **notices** | **notices** |
| Deletes a payment | does not | **notices** | **notices** |
| Slips in a payment nobody made, dated yesterday | does not | **notices** | does not: it is not their payment |
| Changes a payment and its hash in the log | does not | **notices** | **notices** |
| Cuts a payment out of the ledger and the log | does not | **notices** | **notices** |
| Writes a new root without the signing key | does not | **notices** | **notices** |
| Steals the key as well, rewrites the whole log and signs it | does not | does not | **notices** |

The last row is why a check of our own is not enough, and why receipts can be checked outside. Somebody who had never looked would not notice it.

What it costs, on the same machine:

| | |
|---|---|
| Wallet payments at the most the machine can do, with sealing and without (`jwallet-loadgen api --journeys pay`, 10 seconds each, taking turns) | 31.9 a second with it (3 runs), 32.0 without (4 runs): no difference that can be told from noise. **It was not so at first:** 7% fewer in the first runs. Sealing now runs at the lowest priority, in the database and on the machine |
| From a payment to its signed seal, at 30 requests a second (`jwallet-loadgen steady`, 1,293 journals) | half within 1.4 s, 99% within 4.6 s. At the most the machine can do it falls behind, up to 30 s, and catches up afterwards |
| Sealing a backlog, one process | 3,253 journals a second |
| The nightly check of every hash, 31,961 journals (three runs) | 4.8 to 5.4 s, about 6,500 a second. 3,757 on one thread instead of eight |
| Proof that one of 20,000 entries is in the log, and that the log only grew | 26 ms and 9.7 ms |

## When something breaks

30 requests a second throughout. "Noticed for" runs from the first failed or slow (over 1 second) request to the last.
A failed request is one that needed sending again; all of them then succeeded. `make kill-drill`

| what was lost | target | noticed for | first tries that failed | confirmed payments lost |
|---|---|---|---|---|
| core (runs the money) | under 5 seconds | not noticed | 0 (24 before) | 0 of 686 in the run |
| edge_api (answers apps and shops), one copy | under 5 seconds | 1.0 s | 30 | 0 |
| Redis | not noticed | 2 requests took just over a second | 0 | 0 |
| CockroachDB, its only server | under 10 seconds | 4.5 s, one request took 12 s with its repeats | 35 | 0 |

### With several copies

The table above is one of everything. With three database servers and two copies of each service, at the same 30
requests a second (`make copies-drill`; the last column is a small Kubernetes cluster with `components/copies`):

| what was lost | noticed for | first tries that failed | payments lost | on Kubernetes |
|---|---|---|---|---|
| One copy of core, killed | not noticed | 0 | 0 | not noticed |
| One copy of edge_api, killed | not noticed | 0 | 0 | 4 requests it was working on had to be sent again |
| A database server, stopped politely, as in an upgrade | not noticed | 0 or 1 in 5,000 | 0 | not noticed |
| A database server, killed | a wait of 3 to 5 s | 0 to 15, told to try again | 0 | the same |
| A database server, cut off from the network | a wait of 6 s | 18, told to try again | 0 | not tried |
| A release of core and edge_api | | | | not noticed: 0 of 4,133 failed |

The wait is CockroachDB making sure that a server is really gone before another takes over its share of the data. We
tried its settings for doing so sooner: no reliable gain, and a risk of handing over when nothing is wrong. So a killed
database server is not unnoticed, but nobody loses anything and nobody sees an error on the website, which waits and
asks again by itself.

What had to change: core runs a request again by itself when its database server goes away; callers share their
requests between the copies of core; and the "are you alive" checks no longer wait in line behind requests, because a pause
in the database made them fail and took healthy copies away. That fault alone turned a 5-second wait into 158 failures.

### Database logins that expire

On Kubernetes every process has a database user of its own that lasts an hour ([how it works](architecture/0039-database-logins-that-expire.md)). One run of each, on
one k3s machine with four virtual processors that ran everything, with 10 requests a second through the servers of the website. `make login-cluster-drill`, `release.sh`, `backup.sh`

| while people pay | requests | worked the first time | payments missing |
|---|---:|---:|---:|
| Released over the version without logins, which restarts the only database server | 3,222 | 97.6% | 0 of 968 |
| An ordinary release | 999 | 99.9% | 0 of 332 |
| Logins of 40 seconds, Vault killed, every login of core ended, core and edge-api released | 948 | 100% | 0 of 310 |
| Back to the version without logins, and forward again | 2,245 | 100% | 0 of 665 |

`make login-drill`: a Ruby and a Python service, logins of 12 seconds, a real CockroachDB and Vault on one machine.

| | failed |
|---|---|
| Logins replaced, and Vault restarted | 0 of 4,761 transactions |
| Vault away for 24 seconds, twice as long as a login lasts | 0 of 3,589 on the connections there were. 31 of 1,519 when they came to an end, the last 2.8 seconds after Vault was back |
| Every login ended at once | 4 of 992, all within 0.1 seconds |
| Money in the accounts afterwards | the same to the cent |

### Workers that follow their queues

500 sales a second for 30 seconds, by 40 shops whose servers take 0.15 seconds to answer, on one Kubernetes machine with four virtual processors
that ran everything, the database and the shops too. One run of each, after another. `make queue-drill`
([how it works](architecture/0036-workers-follow-their-queues.md))

| 15,000 webhooks | one worker of each kind | as many as the queues ask for |
|---|---|---|
| All delivered after | 119 s | **82 s** |
| Half of the shops' webhooks came within | 46 s | **30 s** |
| 95% came within | 82 s | **43 s** |
| Senders at work | 1 | 2 after 16 s, 4 after 30 s, 6 after 49 s |
| Back to one of each | | 278 s after the last one |
| Lost, or sent twice | 0 | 0 |

One sender delivers some 135 a second, six together some 250. They share four processors with the database, which used about 60% of them, so more senders than
that need a bigger machine. In the first half minute the sales themselves keep the database busy.

| what went wrong | what happened |
|---|---|
| KEDA killed, and a sender killed without warning, in the middle of the rush (`queue_drill.sh kill`) | All 15,000 arrived. 17 came twice, because the sender died before it could write down that they had. Shops are told to expect that |
| The same with a sender that was asked to stop, as Kubernetes does | All 15,000 arrived, none twice |
| The first of these again, with everything encrypted by the mesh, 10,000 webhooks | All 10,000 arrived |
| One shop's server never answers, and 4,000 webhooks wait for it (`queue_drill.sh hang`) | It brought in one more sender, not six |
| KEDA cannot read a queue | The number of workers stays as it is, and an alert follows |

### Losing a whole region

One database over three regions, with a copy of core in each ([0035](architecture/0035-losing-a-region-loses-nothing.md)). **The regions, the distances between
them and the disasters are simulated**, all on one cloud machine with 4 processors: 8, 17 and 26 ms there and back, as measured between Singapore, Kuala Lumpur and Jakarta.
20 payments and transfers a second for a minute. After 10 seconds a region goes silent, and 30 seconds later it comes back. `make regions regions-drill`, 2026-12-31

| what was lost | longest time in which nobody was confirmed | waited over a second | longest wait | sent again | confirmed, and in the books exactly once |
|---|---|---|---|---|---|
| Jakarta, the deciding vote | 0.3 s | nobody | 0.3 s | 0 | 1,178 of 1,178 |
| Kuala Lumpur, next in line | 0.3 s | nobody | 0.3 s | 0 | 1,178 of 1,178 |
| **Singapore, which leads** | **6.3 s** | 137 | 10.4 s | 116 | 1,178 of 1,178 |
| Singapore cut off from the others, but not from its customers | 3.9 s | 125 | 5.4 s | 125 | 1,178 of 1,178 |
| Singapore and Kuala Lumpur at once | 36.2 s: until 6 s after they were back | 586 | 42.4 s | 666 | 1,178 of 1,178 |

Without Singapore a payment took 91 ms (median) instead of 56 ms, because Kuala Lumpur then has to ask Jakarta. In ten runs of losing Singapore nobody was confirmed for
3.4 to 7.9 seconds. "Sent again" is the same request with the same key to another region, as an app would do.

What it costs on an ordinary day, against the same servers without the distance (`make regions-speed`, middle of three rounds in turns): 55 instead of 47 ms for
one customer at a time, and 134 instead of 160 payments a second with 32 at a time.

`/demo/region` plays back a later run for each region, on the same kind of machine: 5.5 seconds for Singapore, the middle of three (4.3 to 6.8), and 0.3 and 0.4 for Jakarta and Kuala Lumpur. All five confirmed 1,178 of 1,178.
`test/regions/run.sh lose REPORT.json` writes the times next to the report.

Regions, cables and clocks broken at random, 27 times in four runs, with a judge over every answer: 3,187 confirmed, none lost, doubled or untrue
([more](correctness.md#the-real-system-while-we-break-it)).

What it found, all fixed: a region that came back got its customers before it led again, and they waited half a second for each payment; a frozen copy of core kept others waiting for as long
as it was frozen, now 5 seconds at most; in one run of losing Singapore Jakarta took the lead instead of Kuala Lumpur, and payments took 450 ms until the database
corrected it, which it now does within 20 seconds and not 10 minutes; and core stayed down when its whole region started at once and the database was not there yet.

### Releases

On the same cluster and at the same pace, `test/recovery/release_drill.sh` releases a new version, with its database
changes, and then puts the old one back. The first run took a whole day of work live in one go: 14 database changes,
from invoices to savings pots.

| release, then back | first tries that failed | slowest 1% | payments lost |
|---|---|---|---|
| All services restarted at once, as `release.sh` did | 69 of 12,525 | 4.3 s | 0 of 3,768 |
| One service at a time, as it does now; two runs | 1 of 13,931 | 0.3 and 0.8 s | 0 of 4,133 |

Nobody noticed the database changes themselves: no request failed in the first 70 seconds, when most of them ran, and
the slowest 1% took under 0.3 seconds. With one copy of each service, restarting core and edge_api under load lost 51 of 1,622 requests at first and
none now, and going back to the version before lost none of 1,043.

A database change that would break the version that is live, or that cannot be run again after an interruption, is
refused before it is merged (`make check-migrations`, `db/README.md`).

### Gradual releases

With `components/canary` on a small Kubernetes cluster in the Istio mesh (one machine with 4 processors, 30 everyday requests a second),
`test/recovery/canary_drill.sh` releases versions that are broken on purpose. Every one was stopped by itself, and every time the old version
was live again for everybody.

| the new version | stopped after | with at most | first tries that failed | payments lost |
|---|---|---|---|---|
| core answers 0.3 s later | 44 s | 5% of the calls | 0 of 7,160 | 0 |
| core crashes after half a minute | 44 s | 5% | 0 of 7,160 | 0 |
| core refuses 1 in 4 good payments, politely: no error anywhere | 1 min 43 s | 5% | 10 of 5,913 | 0 |
| core fails 1 in 10 payments | 75 s | 5% | 8 of 12,525 | 0 |
| core never starts | 5 min | none | 0 of 11,916 | 0 |
| edge_api fails 1 in 5 new orders from shops | 3 min | 5% | 16 of 8,898 | 0 |
| the website misses three script files | under 20 s | none | 0 of 712 | |

The first four ran with the rules as they are now. The other three ran before the counting was last corrected.

A good version went live by itself in 20 minutes while things around it were killed: Argo Rollouts at 5%, Prometheus at 25%, both waypoint
proxies at 50%, and the only copy of core while edge_api had 5%. Of 37,107 requests 113 needed a second try, 91 when the proxies were killed
and 22 when core was. None of 11,179 confirmed money moves was lost, and no other request failed.

How often would it stop a good release? `test/recovery/canary_odds.py` plays them with dice, with 30 operations looked at every 15 seconds in eight ways: none
of 8,000 was stopped, 3 of 16,000 in which an outage hit both versions, and every bad one.

What it does not see: a fault smaller than one point of the calls, or in something so rare that it is not called five times in ten minutes.

| too much at once | before | now |
|---|---|---|
| Twice what the machine can do (300 a second), for 10 seconds; 20 seconds in the run before | Nobody was refused, and everybody waited up to 20 seconds, also after it ended | Everybody has an answer within 0.9 seconds. About half are told to try again, and normal speed is back 5 to 10 seconds after |
| One shop with 80% of all sales | not measured | No effect: 99% within 61 ms |

### Everything at once

Every part above that fits one machine, on at the same time on a small Kubernetes cluster (`overlays/k3s-everything`: 4 virtual processors, 16 GB): the mesh, Vault's
expiring logins, gradual releases, KEDA, ClickHouse, Flink, the data lake, the sealed log and the dashboards. First on a new database, from a release to the last check.

<picture><source media="(prefers-color-scheme: dark)" srcset="images/everything-dark.svg"><img src="images/everything-light.svg" width="100%" alt="Everything at once, on one Kubernetes machine with 4 processors. While customers paid, every part was killed without warning, one after another every 25 seconds: core, edge_api, Redis, Kafka, ClickHouse, the schema registry, the data lake and its storage, Flink, Temporal and its database, Vault, the watchers, a proxy, the mesh, KEDA, Argo, the workers and CockroachDB. In two runs all 7,810 requests each were answered, 97.6 and 96.1 percent of them at the first try, and none of 2,329 confirmed money moves was lost. Afterwards the ledger, the sealed log, and the data lake agreed. Cells, regions, shadow testing, the ledger engine and the copies setup were not part of it."></picture>

**What it costs.** With all of it on, this machine serves about 20 everyday requests a second. At 30 it turns pages away, never payments. That cannot be compared with
[the 150 a second](#the-highest-load-it-takes) below, which was measured without these extras and in another setup.

**What was not part of it.** Cells, regions, shadow testing, the ledger engine and the setup with several copies (`make copies`) have never been on together with the rest.
Nothing here ran on a real server or on several machines.

| what was done | what happened |
|---|---|
| `test/recovery/canary_drill.sh` with a core that refuses 1 in 4 good payments, 30 requests a second | Stopped by itself 1 min 48 s after its first 5% of the calls. 0 of 2,123 confirmed money moves lost. At that pace the machine had more than it can do with everything on: 1,836 of 7,160 first tries, all of them pages, were told to come back, and 5 had not been served after 2 minutes |
| The same with a good version, 20 requests a second | Live for everybody after 26 minutes. 29,653 requests: 883 had to be sent again (pages turned away while the lake loaded), all were answered. **0 of 8,954** confirmed money moves lost |
| `make everything-drill`, 15 requests a second: 19 blows without warning, one every 25 seconds. Killed in turn: Core, edge_api, Redis, Kafka, ClickHouse, the schema registry, the lake and its storage, Flink, Temporal and its database, Vault, everything that watches, a proxy and the mesh itself, KEDA and Argo, the workers, CockroachDB; then core's logins were cut off and a changefeed cancelled | 7,810 requests in each of two runs: 97.6% and 96.1% worked the first time, **all were answered**, and 0 of 2,329 confirmed money moves were lost. Everything came back by itself |
| The same again, one part every 15 seconds and 10 requests a second, while four shops sell and read their reports | 3,066 requests, 97% the first time, all answered, 0 of 924 confirmed money moves lost. 1,013 reports during 1,545 sales had every confirmed sale and no other, 12 of them from the ledger while ClickHouse was gone |
| `make mesh-drill` right after | 2,226 connections tried, every one let in or refused as the rules say. Nothing readable on the wire |
| The books afterwards | Every journal and the sum of all of them zero, every balance what its lines add up to, nothing unexplained on its way, every journal sealed, and the lake the same as the database in all 260,299 rows |

Cells and regions need databases of their own, so they ran on the same kind of machine after it, one at a time, never together with the rest:

| what was done | what happened |
|---|---|
| `make cells-break`, three times | Every one of some 1,520 payments in each run right in the books. Customers of the other cells: 850 of 850 at the first try in two runs. In the other, 4 of 850 were told to try again just after a frozen cell woke up |
| `make cells-busy` | Two shops left the busy cell by themselves, closed for 0.8 and 0.9 s. Books right |
| `make regions-drill` | 1,178 of 1,178 confirmed and in the books exactly once in all five disasters. Nobody was confirmed for 3.4 s without Singapore, 4.4 s when it was cut off, 35.5 s with two regions gone, and 0.3 s without one of the others |

**Found here, now fixed.** With the mesh on, Prometheus was not let through to Argo Rollouts, so two alarms went off on a healthy cluster. Tempo did not know its memory limit and was
killed when it wrote a block under load. The queue drill could not make its shops since logins come from Vault. On a new database, refunds of different payments waited for each other, and 53 of them had to be asked for again. In three more rounds with the fix none did.

### The highest load it takes

Everyday traffic, three requests in ten a payment or transfer, at one pace after another. `make ramp`

| requests a second | answered within a second, first try | payments and transfers alone | told to try again | failed |
|---|---|---|---|---|
| 120 | 100% | 100% | 0 | 0 |
| **150, the highest load held** | 99.2% | 100% | under 1% | 0 |
| 200 | 65.7% | **100%** (52% before) | the rest, all of it browsing and opening checkouts | 0 |
| 300 | 39.4% | **80.2%** (30% before) | the rest | 0 |

Measured without the mesh, Vault, Flink, the lake and the dashboards. With everything switched on the same machine holds about 20 ([above](#everything-at-once)).

What runs out first is the processor, most of it used by the database. Past the limit jwallet keeps doing as much
work as at the limit, and gives up browsing first, then opening a checkout, and payments last. The website and the
app wait and ask again by themselves for up to 6 seconds. Two alerts say when people are being turned away.

## Getting the database back

`make restore-drill` loses the database under load, restores the backups on an empty server, and compares every
journal, posting and balance with what the lost server held at the last backup.

| | target | measured |
|---|---|---|
| Time to a restored database | 15 minutes | 11 seconds for 36,000 journals (72 MB), 19 seconds for 90,000 (178 MB). It grows with the data |
| Data lost when a service or the database process dies | none | none |
| Data lost when the disk is gone | at most 15 minutes, the time between backups | what came after the last backup, and nothing else |

## Still only a target

| target | what it needs |
|---|---|
| 99.9% of requests succeed over a month ([service targets](runbooks/service-targets.md)) | A month of real traffic on a real deployment. The alerts for it are in place |
| All of "With several copies", on separate machines | Three machines, and a free CockroachDB licence key. Everything above ran on one machine, so losing a whole machine, with a copy of everything on it, is not measured |
| Losing a real region | Servers in three real regions. Real cables lose packets and get slower before they fail, and a real load balancer takes its own time to notice |
| Kafka, Redis and Temporal survive the loss of a machine | There is one of each. While one restarts, payments go on, and notifications and payouts wait |
| These speeds from a phone in another country | Measuring from there. These numbers leave out the internet |
| Hundreds of requests a second | More than one machine. This one does about 150 a second, and CockroachDB uses most of it |
