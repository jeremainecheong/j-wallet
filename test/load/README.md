# Load tests

`jwallet-loadgen` (python/packages/jwallet_loadgen) drives core over gRPC from many threads, then proves the
ledger still counts. A run is only reported as VALID when, afterwards:

1. every materialised balance equals the sum of its postings and every journal sums to zero,
2. every wallet the run touched holds exactly what the committed requests say it should, and
3. there is one transfer or payment row and one DONE idempotency record per committed request.

Otherwise the run is VOID and the command exits 1: a faster path that loses or doubles money is broken, not
faster (MaplePay guide, chapter 05).

## Run it

```sh
make up migrate seed                            # CockroachDB
export CORE_TOKEN_LOADGEN=local-only-loadgen-caller-token   # both terminals: core accepts loadgen by this
export $(grep -E "^(JWALLET_FIELD_KEYS|WEBHOOK_SECRET_KEYS)" .env.example)
(cd ruby/core && JWALLET_ALLOW_TEST_FUNDING=1 JWALLET_ALLOW_TEST_ONBOARDING=1 JWALLET_ALLOW_TEST_VERIFICATION=1 \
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

## Scenarios

| name | shape | what it shows |
|---|---|---|
| `spread` | P2P transfers between random pairs of many wallets | the throughput ceiling with little contention |
| `hot-wallet` | every transfer pays one wallet | all writers queue on one balance row: throughput falls, p99 climbs |
| `hot-merchant` | many buyers pay orders of one merchant (OrdersService) | the hot merchant from chapter 05: every payment locks the merchant |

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
