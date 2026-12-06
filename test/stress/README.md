# Break-it suite

Tries to break J-Wallet on purpose and checks, after every test, that the
ledger still balances and no request is left IN_PROGRESS.

| File | What it attacks |
| --- | --- |
| `test_merchant_api_attacks.py` | REST `/v1`: bad keys, malformed and hostile input, oversized bodies, idempotency-key abuse, cross-merchant access, racing confirms, capture vs void, refund storms |
| `test_buyer_and_ops_attacks.py` | Buyer GraphQL: forged tokens, wallet double-spend, racing buyers, wallet vs card, abusive queries; ops GraphQL auth and read-only |
| `test_money_path_races.py` | Core gRPC: racing and replayed holds, split-funding execution, a wallet drained before execution, top-ups, duplicated dispute webhooks |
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

`jwallet-loadgen run --scenarios spread --duration 30 --wallets 2000`, core with 32 gRPC threads:

| Client threads | Committed/s | p50 | p99 | Shed (RESOURCE_EXHAUSTED) |
| ---: | ---: | ---: | ---: | ---: |
| 8 | 142 | 53 ms | 110 ms | 0 |
| 32 | **167** | 182 ms | 359 ms | 165 |
| 64 | 133 | 256 ms | 1.08 s | 14,756 |
| 128 | 108 | 357 ms | 1.25 s | 38,357 |
| 256 | 83 | 644 ms | 1.82 s | 63,672 |

Throughput peaks at about 167 payments/s once core's 32 gRPC threads are all
busy. Past that core sheds requests with RESOURCE_EXHAUSTED and clients retry,
so goodput falls instead of holding flat. The ledger reconciled after every
run and every retried request resolved to one outcome.
