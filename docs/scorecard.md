# Scorecard: speed, accuracy and uptime

Measured 2026-12-29 on one cloud machine (4 vCPU, 16 GB) that ran everything at once: the load, every service, and a
single CockroachDB node. Every number has a command that repeats it. What one machine cannot show is listed as a
target, not as a result.

## Speed

Half of requests are faster than the median, and 1 in 100 is slower than the 99% figure. `make perf`, with
8 people asking at once and never pausing.

| what people wait for | target: median / 99% | measured: median / 99% |
|---|---|---|
| The wallet home screen | 90 / 250 ms | 52 / 207 ms |
| Opening a checkout link | 50 / 120 ms | 27 / 59 ms |
| Paying from the wallet | 160 / 350 ms | 104 / 205 ms |
| Sending money | 120 / 300 ms | 75 / 132 ms |
| A shop creating an order | 65 / 160 ms | 33 / 65 ms |
| A shop's list of 100 sales, a quarter of them refunded | 85 / 180 ms | 72 / 136 ms |
| A shop's balance | 32 / 90 ms | 20 / 40 ms |
| A shop's payouts | 25 / 60 ms | 13 / 25 ms |
| One payout of 1,000 sales, line by line | 350 / 800 ms | 173 / 404 ms |
| Paying out instantly | 250 / 600 ms | 132 / 271 ms |
| The till: ringing up a sale | 95 / 200 ms | 47 / 78 ms |
| The till: waiting for the customer to pay | 28 / 70 ms | 13 / 26 ms |
| The till: the customer opens the sale | 45 / 120 ms | 20 / 47 ms |
| The till: the customer pays | 240 / 500 ms | 129 / 252 ms |
| Paying with a reward | 180 / 380 ms | 89 / 166 ms |
| A buyer's rewards | 40 / 110 ms | 19 / 36 ms |
| A shop's rewards page | 120 / 250 ms | 80 / 184 ms |
| A month's sales report after a day of 600 sales | 800 / 1,700 ms | 398 / 878 ms |
| Opening a subscription plan's link | 115 / 220 ms | 57 / 103 ms |
| A buyer's subscription | 120 / 220 ms | 58 / 104 ms |
| A shop's subscriptions page | 330 / 600 ms | 166 / 294 ms |
| Joining a subscription and paying | 580 / 1,100 ms | 291 / 475 ms |
| Opening an online store | 200 / 450 ms | 106 / 217 ms |
| Ordering ahead, up to paying | 350 / 650 ms | 176 / 320 ms |
| A customer following an order | 90 / 200 ms | 45 / 87 ms |
| The staff's queue, 40 orders waiting | 250 / 450 ms | 130 / 199 ms |
| Payment made to shop's server told | 500 / 2,000 ms | 158 / 297 ms |

The payout page missed its target at first (445 ms). It read the whole ledger to find one payout's lines, so it would
have become slower with every payment anyone made. It now reads only its own lines. The daily release of money to
shops and the lookup of a card payment by its Stripe reference had the same fault, also fixed.

Everyday traffic, 30 requests a second for 30 minutes (`make soak`): 53,655 requests, none failed.
Median 24 ms, 99% within 71 ms, 99.9% within 116 ms, slowest 206 ms. The last minutes were no slower than the first.
Open files and threads did not grow. Core's memory rose from 140 to 154 MB; under heavier load afterwards it levelled
off at 170 MB, so we see no leak.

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

## Accuracy

Target: the ledger is never wrong, not by a cent.

| test | result |
|---|---|
| Random transfers, payments, racing refunds and holds, with lost answers, doubled requests and replays, compared with a second set of books kept apart. `make fuzz` | Agree to the cent. The last three runs made 1,698 payments, 1,665 transfers and 1,131 refunds |
| The same, while core is killed every 9 to 12 seconds or the database is killed | **Found a fault, now fixed.** A transfer could go through after its sender was told it was declined, if a copy of the request arrived late. The ledger balanced, but a buyer who sent it again would have paid twice. A refusal is now final |
| Does that test notice mistakes? Core was broken on purpose, twice | Both caught: half a cent rounded the wrong way, and a repeat run twice in 2% of cases |
| Payments and transfers confirmed to someone, then looked up in the database, across every run on this page | 28,759 confirmed, 0 missing |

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

| too much at once | before | now |
|---|---|---|
| Twice what the machine can do (300 a second), for 10 seconds; 20 seconds in the run before | Nobody was refused, and everybody waited up to 20 seconds, also after it ended | Everybody has an answer within 0.9 seconds. About half are told to try again, and normal speed is back 5 to 10 seconds after |
| One shop with 80% of all sales | not measured | No effect: 99% within 61 ms |

### The highest load it takes

Everyday traffic, three requests in ten a payment or transfer, at one pace after another. `make ramp`

| requests a second | answered within a second, first try | payments and transfers alone | told to try again | failed |
|---|---|---|---|---|
| 120 | 100% | 100% | 0 | 0 |
| **150, the highest load held** | 99.2% | 100% | under 1% | 0 |
| 200 | 65.7% | **100%** (52% before) | the rest, all of it browsing and opening checkouts | 0 |
| 300 | 39.4% | **80.2%** (30% before) | the rest | 0 |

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
| Kafka, Redis and Temporal survive the loss of a machine | There is one of each. While one restarts, payments go on, and notifications and payouts wait |
| These speeds from a phone in another country | Measuring from there. These numbers leave out the internet |
| Hundreds of requests a second | More than one machine. This one does about 150 a second, and CockroachDB uses most of it |
