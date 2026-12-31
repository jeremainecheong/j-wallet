# Load tests

One command per question. Results against our targets are in [docs/scorecard.md](../../docs/scorecard.md).

| question | command | takes |
|---|---|---|
| Is what people wait for still fast? | `make perf` | 2 min |
| How much can it take, and what happens past that? | `make ramp` | 3 min |
| Can the ledger be made wrong by a cent? | `make fuzz`, `SEED=n` to repeat a run | 1 min |
| Does anything leak or slow down over time? | `make soak`, `MINUTES=30` | 30 min |
| How long do people notice a dead service, and is anything lost? | `make kill-drill` | 2 min |
| The same with two copies of everything and three database servers | `make copies`, then `make copies-drill` | 4 min, then 4 |
| A release and its database changes, and then back, on Kubernetes | `test/recovery/release_drill.sh OVERLAY TAG` | 5 min |
| Does a bad version stop by itself, on Kubernetes? | `test/recovery/canary_drill.sh OVERLAY TAG stopped`, with the bad versions in `test/recovery/faults` | 5 min |
| How often would it stop a good one? | `python3 test/recovery/canary_odds.py` | 1 min |
| Is it still fast with years of business in the books? | `jwallet-loadgen history`, then `make perf`, below | 2 h for all of it, less with fewer payments |
| Do the books match, to the cent? | `jwallet-loadgen books` | under a minute, or a few with 90 million ledger lines |
| Does any query read a whole table that keeps growing? | `make check-queries` | 5 min |
| Can we get the database back? | `make restore-drill` | 1 min |
| What does a burst, a busy shop or a deploy do? | `jwallet-loadgen steady`, below | you choose |
| How many payments can the ledger alone record, without orders and events? Compared with our own engine | `test/load/ledger_only.rb` in ruby/core, `make engine-bench` | 1 min |
| How does core behave when many writers want the same rows? | `jwallet-loadgen run` | 1 min |

`jwallet-loadgen` (python/packages/jwallet_loadgen) drives core over gRPC from many threads, then proves the
ledger still counts. A run is only reported as VALID when, afterwards:

1. every materialised balance equals the sum of its postings and every journal sums to zero,
2. every wallet the run touched holds exactly what the committed requests say it should, and
3. there is one transfer or payment row and one DONE idempotency record per committed request.

Otherwise the run is VOID and the command exits 1: a faster path that loses or doubles money is broken, not
faster.

## Run it

```sh
make up migrate seed                            # CockroachDB
export CORE_TOKEN_LOADGEN=local-only-loadgen-caller-token   # both terminals: core accepts loadgen by this
export $(grep -E "^(JWALLET_FIELD_KEYS|WEBHOOK_SECRET_KEYS)" .env.example)
(cd ruby/core && JWALLET_ALLOW_TEST_FUNDING=1 JWALLET_ALLOW_TEST_ONBOARDING=1 JWALLET_ALLOW_TEST_VERIFICATION=1 RISK_MODE=observe \
  MAIL_SECRETS_KEY=local-only-not-a-secret-0123456789abcdef \
  DATABASE_URL=postgresql://ruby_core@localhost:26257/jwallet?sslmode=disable bundle exec bin/core)
cd python
export ADMIN_DATABASE_URL=postgresql://root@localhost:26257/jwallet?sslmode=disable
uv run --python 3.14t jwallet-loadgen run --threads 16 --duration 15 --json /tmp/t.json
UV_PROJECT_ENVIRONMENT=.venv-3.14 uv run --python 3.14 jwallet-loadgen run --json /tmp/gil.json
uv run jwallet-loadgen compare /tmp/gil.json /tmp/t.json
uv run --python 3.14t jwallet-loadgen probe     # do threads run in parallel here at all?
```

On Kubernetes (`make kind` sets the token; elsewhere run `LOADGEN=1 deploy/k8s/scripts/secrets.sh` first): `kubectl apply -k deploy/k8s/components/loadgen`, then `kubectl -n jwallet logs -f job/loadgen`.

## Is it still fast? `make perf`

Needs the whole stack with changefeeds and a raised per-merchant rate limit, or the limiter is what gets measured:
`RATE_LIMIT_PER_SECOND=100000 test/stress/stack.sh core edge dispatcher delivery`.

It drives edge_api over HTTP on 8 threads, 5 seconds per journey, then compares each with
`test/load/targets.json` and exits 1 on a miss, a failed request or a ledger that does not add up. It takes about
two minutes. Run single journeys with `jwallet-loadgen api --journeys pay,balance` and only webhooks with
`jwallet-loadgen webhooks`.

| journey | before: per s, p50, p99 | after: per s, p50, p99 | after, second run | target p50 / p99 |
|---|---|---|---|---|
| wallet-page: the wallet home screen | 85, 95 ms, 134 ms | 176, 41 ms, 116 ms | 149, 49 ms, 164 ms | 90 / 250 ms |
| checkout-page: opening a checkout link | 210, 35 ms, 69 ms | 344, 22 ms, 48 ms | 195, 39 ms, 81 ms | 50 / 120 ms |
| pay: paying an order from the wallet | 44, 139 ms, 294 ms | 66, 86 ms, 155 ms | 54, 108 ms, 201 ms | 160 / 350 ms |
| send-money: to another buyer | 76, 104 ms, 142 ms | 129, 60 ms, 98 ms | 113, 69 ms, 114 ms | 120 / 300 ms |
| create-order: `POST /v1/orders` | 130, 57 ms, 111 ms | 252, 29 ms, 82 ms | 211, 36 ms, 81 ms | 65 / 160 ms |
| orders-page: 100 orders | 137, 56 ms, 88 ms | 155, 49 ms, 89 ms | 129, 59 ms, 111 ms | 85 / 180 ms |
| balance: `GET /v1/balance` | 281, 27 ms, 51 ms | 519, 15 ms, 30 ms | 428, 18 ms, 37 ms | 32 / 90 ms |
| payouts-page | 538, 14 ms, 26 ms | 682, 11 ms, 25 ms | 525, 14 ms, 31 ms | 25 / 60 ms |
| webhooks: order committed to merchant notified | 33, 16,552 ms, 30,389 ms | 126, 192 ms, 327 ms | 120, 181 ms, 312 ms | 500 / 2,000 ms |

The second run also has the billing and per-address limit work that landed the same day, and more services
running beside it. The checkout page gained in one run and not in the other, and the orders
and payouts pages did not change beyond noise: the orders query takes 3 ms of its 50, the rest is outside the
database.

These orders-page numbers are for unpaid orders. The journey now lists 100 paid ones, a quarter refunded, which takes
about 72 ms: do not compare it with this table.

Measured 2026-12-29 on a 4 vCPU, 16 GB cloud VM running the load, every service and a single CockroachDB node, so
the parts compete for CPU and absolute numbers on real hardware will differ. A merchant's server takes 100 ms to
answer in the webhooks row, which is part of the lag. Targets are roughly twice the measured median: the same build
varies by up to a third between runs here, and a check that fails at random gets ignored. They catch a journey
that got twice as slow, not one that got 10% slower.

Nine journeys came later, for payouts, the till and rewards (`shops.py`). Their setup takes most of a minute: it builds
a payout of 1,000 sales and 120 shops that may each pay out instantly once. Their numbers are on the scorecard.

`reports` opens a month's sales report, next to the month before, of a shop that has sold 600 times today. Finished days are stored, so
today's sales are most of the work: alone on the machine the figures take 125 ms, and the target is for 8 people asking at once.

The till is timed as a busy shop uses it: at a location, by somebody who typed their PIN and is clocked in. `till-totals` adds up
everything since the till was last closed, and `staff-hours` a month of hours, sales and shared tips.

Four more are for subscriptions (`subscriptions.py`): 10 shops with 100 members each. Joining is one call that writes the
subscription, its order and the payment together, so it takes about twice as long as creating an order and paying it.

Four more are for the online store (`stores.py`): 4 shops with 24 items and 40 paid orders waiting at each. Placing an order
holds the stock and makes the order to pay in one step.

**Comparing two versions.** Run both cores at once on different ports (`CORE_GRPC_PORT`) against the same database and
alternate `jwallet-loadgen run --target`. A list, `--target 127.0.0.1:50051,127.0.0.1:50052`, spreads the load over copies of core. Numbers from different days, or before and after the database grew, do
not compare.

## With years of business in the books

A page can be fast in a new database and slow in a full one. `history` fills an empty, migrated database with two years
of business that looks like business:

- **Shops** of eleven trades, each with its own prices, opening hours, busy days, seasons and rate of refunds. A few are
  huge and most are small: the biggest 1% make 59% of all sales, and one shop makes 5%.
- **Customers** who come back: three payments in four are by somebody who had paid that shop before, and yet two thirds of a
  shop's customers were seen only once.
- **Everything that follows from a sale:** top-ups before the money runs out, cards and guests, refunds, disputes won and
  lost, stamp cards and the free ones they earn, transfers between friends, and a release and a payout for every day a shop sold something.

Every journal sums to zero, every balance is the sum of its lines, and no wallet was ever below zero on the way.
The same size gives the same books, apart from the ids of what is made through the API.

```sh
uv sync                                                        # with numpy, which only `history` needs
uv run jwallet-loadgen history --buyers 2200000 --shops 20000 --sales 44000000 --transfers 3300000 --books /tmp/books.json
uv run jwallet-loadgen nightly                                 # what the schedules have to catch up with, timed
LOADGEN_BOOKS=/tmp/books.json uv run jwallet-loadgen api       # every page and payment, on the people and shops in it
uv run jwallet-loadgen books                                   # every balance and journal, added up again
```

That is 44 million payments and 202 million ledger lines. On 4 processors and 16 GB it took 89 minutes to load, 48 GB of disk, and 5 GB of memory for the
generator, so give the database `--cache=2GiB` while it loads. Adding everything up again takes 7 minutes. `nightly` has two years to
catch up with for every shop, which takes hours: `--minutes 30` stops each job after that long. What was measured
is in the [scorecard](../../docs/scorecard.md#with-years-of-business-in-the-books).

The rows go straight into the tables (`IMPORT INTO`), so nothing here says how fast jwallet takes payments; `run` does. It needs core and
edge running, and the sign-ins it writes last 12 hours. With little room on the disk it cannot finish: CockroachDB
stops when less than 5% of it is free. To use a third less disk, set this before you start:
`SET CLUSTER SETTING storage.sstable.compression_algorithm = 'good'`.

Run `nightly` before you time pages. Until the reports of two years are made, the first person to open one waits for them.

What it leaves out: the lines of orders, the daily settlement of card charges by Stripe, summer time, and what customers agreed to share with
shops. A dispute is held from what the shop has pending.

`make check-queries` finds most of these faults without any of that data. It cannot tell how slow something is, or that a
query reads all of one busy shop, which is what this is for.

## The highest load: `make ramp`

Offers the mix of `steady` at 75 to 600 requests a second, 8 seconds each, and does not stop when it breaks. It
reports how many were answered within a second on the first try, the same for payments alone, how many were told to
wait, and how busy each part's processor was. The highest load is the last pace at which 99% held.

edge_api decides whom to turn away in `app/lib/overload.rb` from how many requests are waiting: browsing from 35% of
`MAX_WAITING_REQUESTS` (150), opening a checkout or a till sale from 70%, payments only when it is full. Each answer
says when to come back. The website asks again by itself (`web/lib/patience.ts`). Tried and not kept: 24 threads for
edge_api in place of 8. It did not raise the highest load, because the database's processor is what runs out.

**Watch for whole-table reads.** They are fast on a small database and get slower with every sale. In CockroachDB,
`crdb_internal.statement_statistics` marks them (`metadata->>'fullScan'`). Three were found that way. Run core as
`ruby_core`, never `root`: as root, the spec that tries to rewrite a posting succeeds and leaves a broken journal.

## Everyday traffic, with something going wrong

`jwallet-loadgen steady` sends a mix of page views, payments and transfers at a fixed pace, whether or not earlier
ones were answered, and times each from the moment it was due. So a stall counts against everyone it kept waiting,
which `make perf` cannot see. A failed request is counted, then sent again with the same key as our client libraries
do. Afterwards every payment and transfer that was confirmed is looked up in the database.

```sh
jwallet-loadgen steady --rate 30 --duration 40 --hot-share 0.8              # one shop has 80% of the sales
jwallet-loadgen steady --rate 30 --duration 40 --burst 10:10:300 --threads 4000   # twice what this machine can do
jwallet-loadgen steady --edge http://CLUSTER-IP:3001 --rate 30 --duration 90 \
  --event "10:kubectl -n jwallet rollout restart deploy/core" \
  --event "50:kubectl -n jwallet rollout restart deploy/edge-api"            # a deploy
```

If the report says the load generator sent requests late, it ran out of threads and the times mean little.

`jwallet-loadgen fuzz` keeps its own books beside the ledger while it throws transfers, payments, racing refunds and
holds at core, loses answers, sends requests twice and replays old ones. `--disrupt "COMMAND"` runs something during
it, such as a script that kills core. To check that it still catches mistakes, break core on purpose: it found both a
fee rounded down at exactly half a cent, and an idempotency check skipped 2% of the time.

## Scenarios

| name | shape | what it shows |
|---|---|---|
| `spread` | P2P transfers between random pairs of many wallets | the throughput ceiling with little contention |
| `hot-wallet` | every transfer pays one wallet | all writers queue on one balance row, which has a floor to check: throughput falls, p99 climbs |
| `hot-merchant` | many buyers pay orders of one merchant (OrdersService) | the hot merchant from chapter 05: every payment locks the merchant |
| `ready-orders` | buyers pay orders at 200 shops that were made before the clock starts (`--orders`, 5,000) | how many payments a second core takes, and nothing else |
| `regulars.py` (a script beside this file) | customers of a loaded history pay at the shops they went to before | the same as `ready-orders`, when nothing is fresh in the database's memory |
| `many-shops` | buyers pay orders at 200 shops | an ordinary day, to leave running for hours and count to the cent afterwards |

Add one by subclassing `Scenario` in `scenarios.py` (setup, `next_op`, and how a committed request changes
balances) and registering it in `SCENARIOS`.

## Reading the report

- **committed/s** counts distinct requests that committed, once each, however many retries it took.
- **declined** are expected business answers (insufficient funds). **tech errors** are failures retrying will
  not fix. **retries** are extra attempts with the same key after ABORTED, UNAVAILABLE or a timeout. They are
  always reported apart, so errors can never pass as throughput.
- **p50/p99** are per committed request, first send to final answer, retries included. Load is closed-loop
  (each thread waits for its answer), so latency under overload is understated; compare runs, not absolutes.
- **client cores busy** is the workers' summed CPU time over wall time: how many cores loadgen itself used at
  once. Above 1.0 is only possible with the GIL off.
- **GIL** is checked at start and again after the run, because importing a C extension that is not
  free-threading ready silently turns it back on.

## Why there is no grpcio

grpcio has no free-threaded build; importing it would re-enable the GIL and make every loadgen thread take
turns. loadgen speaks gRPC directly instead: `grpc_h2.py` sends HTTP/2 frames with the pure-Python `h2`
library, and `proto.py` encodes the few messages by field number (tested byte-for-byte against core's
own protobuf runtime). One connection per thread, nothing shared, so nothing serialises the workers.

## What the first runs showed (4 vCPU cloud VM, core and CockroachDB on the same machine)

| build | GIL | probe speedup (4 threads) | spread committed/s | spread p99 | hot-wallet committed/s | hot-wallet p99 |
|---|---|---:|---:|---:|---:|---:|
| 3.14 | on | 0.93x | 184 | 152 ms | 44 | 436 ms |
| 3.14t | off | 2.45x | 169 | 192 ms | 43 | 560 ms |

hot-merchant (3.14t, after PR 3 landed): 37 payments/s, p99 2.2 s, VALID. All runs VALID. The probe shows 3.14t really runs Python threads in parallel. The load numbers do not move,
because loadgen used about 0.1 of a core: the bottleneck is core (Ruby threads under its own lock) and
CockroachDB, not the client. The hot wallet cuts throughput by three quarters and multiplies p99, which is
the chapter 05 lesson: contention on one row, not CPU, sets the ceiling.

## Hot accounts and what was tried (2026-12-29, 32 threads, same machine)

Old and new core side by side on one database, alternating, two 6 second runs each, all VALID:

| scenario | before: committed/s, p50, p99 | after: committed/s, p50, p99 |
|---|---|---|
| spread | 194, 150 ms, 371 ms | 223, 129 ms, 335 ms |
| hot-merchant | 60, 283 ms, 1,593 ms | 94, 183 ms, 503 ms |

What helped: balances without a floor in 16 shards (`db/migrations/0160_balance_shards.sql`), fewer statements per
request, short wallet activity queries instead of one that joined everything, 8 edge_api threads instead of 3, and a
webhook sender that claims work for 32 threads rather than sending in batches from 4.

What did not help, so it is not here: prepared statements (CockroachDB already caches these plans), YJIT for core (it
waits on the database; edge_api has it on), a SQL view adding up the shards (it scanned whole tables), and forcing
generic plans for wallet activity (slower). The limit now is CockroachDB's CPU: about 2 of the 4 cores under load.
A wallet that everyone pays (`hot-wallet`) still queues on one row by design, because that row is what stops it
going below zero.
