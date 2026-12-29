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
| Payment made to shop's server told | 500 / 2,000 ms | 175 / 299 ms |

The orders list was measured again after it began to show refunds, which cost it about 6 ms; until then this check
used unpaid orders and read 55 / 100 ms. The other pages met their targets again in the same run. Not measured from
outside core yet: the page of one payout. Inside core its summary takes about 136 ms for a payout of 5,000 sales.

Everyday traffic, 30 requests a second for 30 minutes (`make soak`): 53,655 requests, none failed.
Median 24 ms, 99% within 71 ms, 99.9% within 116 ms, slowest 206 ms. The last minutes were no slower than the first.
Open files and threads did not grow. Core's memory rose from 140 to 154 MB; under heavier load afterwards it levelled
off at 170 MB, so we see no leak.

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

| deploy or rollback on Kubernetes, one pod per service | failed before | failed now |
|---|---|---|
| Restart core and edge_api under load | 51 of 1,622 | 0 |
| Upgrade core from the version before, then restart both | not measured | 0 |
| Roll both back to the version before | not measured | 0 of 1,043 |

The first deploy of this version still drops a few requests (15 of 3,682 here), because the pods it replaces do not
yet wait for traffic to move away.

| too much at once | before | now |
|---|---|---|
| Twice what the machine can do (300 a second), for 10 seconds; 20 seconds in the run before | Nobody was refused, and everybody waited up to 20 seconds, also after it ended | Everybody has an answer within 0.9 seconds. About half are told to try again, and normal speed is back 5 to 10 seconds after |
| One shop with 80% of all sales | not measured | No effect: 99% within 61 ms |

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
| Losing a database server goes unnoticed, and losing its disk loses nothing | Three CockroachDB nodes on separate machines. With one, a crash costs about 5 seconds |
| Losing an edge_api process goes unnoticed | A second copy. With one, a crash costs a second or two, a deploy nothing |
| These speeds from a phone in another country | Measuring from there. These numbers leave out the internet |
| Hundreds of requests a second | More than one machine. This one does about 150 a second, and CockroachDB uses most of it |
