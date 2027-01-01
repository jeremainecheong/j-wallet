# Stress and attack tests

Attacks jwallet on purpose and checks, after every test, that the ledger still balances and no request is left IN_PROGRESS.

| File | What it attacks |
| --- | --- |
| `test_merchant_api_attacks.py` | REST `/v1`: bad keys, malformed and hostile input, oversized bodies, idempotency-key abuse, cross-merchant access, racing confirms, capture vs void, many concurrent refunds |
| `test_buyer_and_ops_attacks.py` | Buyer GraphQL: forged tokens, wallet double-spend, racing buyers, wallet vs card, abusive queries; ops GraphQL auth and read-only |
| `test_money_path_races.py` | Core gRPC: racing and replayed holds, split-funding execution, a wallet drained before execution, top-ups, duplicated dispute webhooks, payouts (racing, replayed, racing holds) |
| `test_buyer_account_attacks.py` | Buyer accounts: sign-in code guessing, replay and rate limits, a day's cap on wrong guesses, account enumeration (sign-in and send-by-email), demo sign-in takeover, another buyer's saved cards and card payments, KYC limit races (top-ups, sends, recipient cap), forged, replayed and shuffled Stripe Identity webhooks |
| `test_infra_kills.py` | CockroachDB and Temporal restarted mid-payment, Kafka and Redis stopped, core killed mid-confirm |

## Running it

```sh
make up migrate seed changefeeds          # plus redis
(cd python && uv run stripe-fake --port 12111 --webhook-url http://127.0.0.1:4010/stripe/webhooks --webhook-secret whsec_stress &)
test/stress/stack.sh && test/stress/stack.sh --keys
set -a; . /tmp/stress/env; set +a
export ADMIN_DATABASE_URL=postgresql://root@localhost:26257/jwallet?sslmode=disable STRIPE_FAKE_URL=http://127.0.0.1:12111 \
  CHAOS_TEMPORAL_CLI="docker exec jwallet-temporal-1 temporal" CHAOS_TEMPORAL_ADDRESS=temporal:7233
cd python && uv run pytest ../test/stress --ignore=../test/stress/test_infra_kills.py
STRESS_DOCKER=docker STRESS_STACK=$PWD/../test/stress/stack.sh uv run pytest ../test/stress/test_infra_kills.py
```

`test_infra_kills.py` restarts containers, so run it on its own, last. CI runs
both in `.github/workflows/ci-stress.yml`.

## Load ramp (December 2026, 4 vCPU, everything on one machine)

`jwallet-loadgen run --scenarios spread --wallets 2000`, payments per second (p99):

| Client threads | Before: 32 handler threads | After: queue in core |
| ---: | ---: | ---: |
| 8 | 142 (110 ms) | 143 (118 ms) |
| 32 | 167 (359 ms) | 166 (415 ms) |
| 64 | 133 (1.08 s) | 161 (1.18 s) |
| 128 | 108 (1.25 s) | 150 (2.73 s) |
| 256 | 83 (1.82 s) | 152 (6.09 s) |

Before, core ran 32 gRPC handler threads, and the Ruby gRPC server answers RESOURCE_EXHAUSTED the moment none is free. Above 32
clients, retries displaced new requests and throughput fell by half. Now core keeps 256 lightweight handler threads that queue for
16 database connections (up to 4 s, then UNAVAILABLE), so throughput holds at the ceiling and only latency grows with load. The
ceiling itself (~150-165/s here) is CockroachDB on a shared 4-vCPU box: in-process, without gRPC, core reaches the same rate, and
two core processes split it rather than doubling it. Each ledger posting now takes two statements instead of five (14 to 10 per
transfer).

## Second round (December 2026, same machine)

CockroachDB was CPU-bound (about 270% of 4 vCPUs at the ceiling), so the work
was to send it fewer statements per payment. `jwallet-loadgen run`, payments
per second (p50 / p99):

| Run | Before | After |
| --- | ---: | ---: |
| spread, 1 thread | 47 (20 / 34 ms) | 69 (14 / 22 ms) |
| spread, 8 threads | 143 (52 / 107 ms) | 217 (34 / 79 ms) |
| spread, 32 threads | 168 (178 / 407 ms) | 213 (138 / 339 ms) |
| spread, 128 threads | 159 (728 ms / 2.3 s) | 207 (553 ms / 1.9 s) |
| hot-wallet, 16 threads | 75 (120 ms / 1.3 s) | 95 (159 / 338 ms) |
| hot-merchant, 32 threads | 49 (363 ms / 2.1 s) | 59 (281 ms / 1.7 s) |

- A transfer reads both buyers' KYC policies in one statement (was four),
  and skips the send-window sum for buyers with no window.
- `Ledger.post` takes a block of extra INSERTs (the transfer or payment row
  and its outbox event) and writes them in the journal's own statement.
- Ledger account ids (merchant buckets, platform accounts) are remembered
  per process once the transaction that read them commits.
- A wallet payment no longer reads the merchant twice or the order again
  after completing it (`UPDATE ... RETURNING`).
- Wallet activity: each source takes only its newest page of rows before
  joining, the query uses bind parameters and fixed lookup joins (planning
  it cost more than running it). First page on a wallet with 5,750 entries:
  84 ms to 28 ms.

Tested and rejected: writing the idempotency key's DONE update in the journal statement too. It measured no faster.
