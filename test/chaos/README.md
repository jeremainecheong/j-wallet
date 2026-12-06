# Chaos tests

Each test injects one fault and asserts exactly one financial effect, then (via an autouse fixture) that the
whole ledger still balances. They run against live services and skip when those are not reachable.

```sh
cd python && uv run pytest ../test/chaos -v -rsx
```

| test | fault | status |
|---|---|---|
| `test_lost_responses.py` | response lost after commit, 24 concurrent copies of one request, key reused with other params, a shuffled storm of duplicated and dropped requests | runs |
| `test_core_crash.py` | core killed with SIGKILL mid-load, then restarted; every request retried until definite | runs when `CHAOS_CORE_KILL_CMD` and `CHAOS_CORE_START_CMD` are set |
| `test_webhooks.py` | Stripe webhooks duplicated 4x, shuffled, concurrent; a forged signature | runs when `STRIPE_BRIDGE_URL` and `STRIPE_WEBHOOK_SECRET` are set; the dedup test is xfail until the stripe-bridge EventStore fix lands |
| `test_pending_faults.py` | Temporal worker killed mid-workflow, Stripe commit-then-drop, a consumer falling behind | written down, skipped until the payment workflow, stripe_fake hooks and consumers land |

A finding the storm test pinned down: a declined request does not burn its key. Core rolls the key's claim
back with the decline, so the same request can commit later once the wallet has money. Only a committed
outcome is final for a key.

Faults against Stripe go through stripe_fake's control API (`/_fake/faults`, `/_fake/webhooks/replay`,
`/_fake/effects`), agreed with the stripe_fake PR.
