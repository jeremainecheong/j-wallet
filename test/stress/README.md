# Break-it suite

Tries to break J-Wallet on purpose and checks, after every test, that the
ledger still balances and no request is left IN_PROGRESS.

| File | What it attacks |
| --- | --- |
| `test_merchant_api_attacks.py` | REST `/v1`: bad keys, malformed and hostile input, oversized bodies, idempotency-key abuse, cross-merchant access, racing confirms, capture vs void, refund storms |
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

Before, core ran 32 gRPC handler threads, and the Ruby gRPC server answers
RESOURCE_EXHAUSTED the moment none is free. Past 32 clients the retries
crowded out real work and throughput fell by half. Now core keeps 256 cheap
handler threads that wait in line for 16 database connections (up to 4 s,
then UNAVAILABLE), so throughput holds at the ceiling and only latency grows
with load. The ceiling itself (~150-165/s here) is CockroachDB on a shared
4-vCPU box: in-process, without gRPC, core reaches the same rate, and two
core processes split it rather than doubling it. Each ledger posting now
takes two statements instead of five (14 to 10 per transfer).
