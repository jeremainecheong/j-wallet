# Chaos tests

Each test injects one fault and asserts exactly one financial effect, then (via an autouse fixture) that the
whole ledger still balances. They run against live services and skip when those are not reachable.

```sh
cd python && uv run pytest ../test/chaos -v -rsx
```

| test | fault | status |
|---|---|---|
| `test_lost_responses.py` | response lost after commit, 24 concurrent copies of one request, key reused with other params, duplicated, dropped and reordered requests | runs |
| `test_core_crash.py` | core killed with SIGKILL mid-load, then restarted; every request retried until definite | runs when `CHAOS_CORE_KILL_CMD` and `CHAOS_CORE_START_CMD` are set |
| `test_webhooks.py` | Stripe webhooks duplicated 4x, shuffled, concurrent; a forged signature; card payments whose events are held, released shuffled and replayed 3x | runs when `STRIPE_BRIDGE_URL` and `STRIPE_WEBHOOK_SECRET` are set (stripe-bridge needs Temporal up to boot) |
| `test_stripe_faults.py` | Stripe create answered with commit-then-drop, a dropped connection, 500, 409 lock_timeout | runs with `STRIPE_FAKE_URL` and `CHAOS_TEMPORAL_CLI` |
| `test_worker_kill.py` | orchestrator and stripe-bridge workers SIGKILLed while every Stripe create is in flight | also needs `CHAOS_WORKERS_KILL_CMD` and `CHAOS_WORKERS_START_CMD` |
| `test_recovery.py` | a workflow that never started, or was terminated while Stripe was charging, refunding or transferring; the same days later, when Stripe has forgotten the key; a dispute whose webhook never arrived | needs `STRIPE_FAKE_URL`, `CHAOS_TEMPORAL_CLI` and `ADMIN_DATABASE_URL`; the dispute also `CHAOS_BACKFILL_WITHIN` and stripe-bridge's `bin/sweeper` |
| `test_payouts_on_demand.py` | shops asking for payouts at the same moment as the daily run, holds, sales with rewards and refunds; core, the workers, CockroachDB or Temporal killed while instant payouts are on their way, with some banks turning them down | needs `STRIPE_FAKE_URL`, `CHAOS_TEMPORAL_CLI` and `ADMIN_DATABASE_URL`; each crash its own command. `CHAOS_PAYOUT_SHOPS` sets the size (24) |
| `test_consumer_lag.py` | merchant webhook consumer down while 40 payments pile up, then killed again mid-catch-up | needs `CHAOS_CONSUMER_KILL_CMD`, `CHAOS_CONSUMER_START_CMD`, `CHAOS_WEBHOOKS_CMD`, changefeeds and bin/deliver |

The test with duplicated and dropped requests confirmed one rule: a declined request does not use up its key. Core rolls the key's
claim back with the decline, so the same request can commit later once the wallet has money. Only a committed outcome is final for
a key.

A card payment counts as happening once when it has one payment row, one ledger journal, one PaymentIntent
at Stripe (searched by `jwallet_attempt_id`) and one applied create for its Idempotency-Key
(`/_fake/effects`). Faults against Stripe go through stripe_fake's control API.

In production, edge_api starts PaymentWorkflow after core's StartCardPayment. The card tests start it themselves with the Temporal
CLI under the same workflow id, so the chaos stack needs no edge_api; test/e2e covers the checkout path through edge_api. The CI
job `load-and-chaos` runs every test here against the whole stack; see `.github/workflows/ci-load.yml` for the exact commands.

Restart stripe_fake with a new `--seed` whenever the database outlives it: its ids are deterministic per
seed, so a restarted fake reuses PaymentIntent ids that core has already recorded.
