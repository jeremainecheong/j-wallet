# <picture><source media="(prefers-color-scheme: dark)" srcset="../../../docs/images/icons/search-dark.svg"><img src="../../../docs/images/icons/search-light.svg" width="26" alt=""></picture> jwallet_recon

Python 3.14t workers that claim `recon.runs` rows (ADR 0004) and write only to `recon.*` (ADR 0003).

- `ledger_integrity`: our books against themselves (balances vs postings, journals sum to zero, what shops set
  aside for rewards and gift cards, and every shop's finished report days vs postings).
- `stripe_match`: our captures, refunds, transfers and payouts against Stripe's balance transactions and
  connected-account payouts, by reference, amount, currency and window. See
  `docs/runbooks/stripe-reconciliation-exception.md`.

## Schedule

The orchestrator's `stripe-match` Temporal schedule queues a run every `STRIPE_MATCH_EVERY_SECONDS`
(default 3600) through `ruby/orchestrator` (`Workflows::StripeMatch`).

## Enqueue a run by hand

```sql
INSERT INTO recon.runs (run_type, window_start, window_end, idempotency_key)
VALUES ('stripe_match', now() - INTERVAL '1 day', now(), 'manual-' || gen_random_uuid()::STRING);
```

## Stripe reads

Stripe's sandbox allows 25 requests per second and a limited monthly read allocation, so:
one token bucket paces every thread (`RECON_STRIPE_RPS`, default 5); lists are read 100 per page with
`expand[]=data.source`; each mirrored time range is recorded in `recon.stripe_sync_cursors` and never
read again (balance transactions do not change), and only payouts still in flight are re-read.
Live keys are refused.

## Free-threading

<picture><source media="(prefers-color-scheme: dark)" srcset="../../../docs/images/threads-dark.svg"><img src="../../../docs/images/threads-light.svg" width="100%" alt="Reconciliation in free-threaded Python. Core leaves a job as a row, recon claims it, reads our books as a read-only user and Stripe&#x27;s lists at five requests a second, and compares them in several threads. Comparing 400,000 items takes 1.73 seconds with one thread and 0.71 with eight, 2.4 times faster. With the usual global lock more threads do not help: 2.12 seconds with one, 2.07 with eight."></picture>

`uv run --python 3.14t jwallet-recon-bench --items 200000` matches synthetic data with 1, 2, 4 and 8
threads. On a 4-core cloud machine (2026-12-06, 400k items):

| Build | GIL | 1 thread | 2 | 4 | 8 |
| --- | --- | --- | --- | --- | --- |
| 3.14.6t | off | 1.73 s | 1.16 s (1.5x) | 0.77 s (2.2x) | 0.71 s (2.4x) |
| 3.14.6 | on | 2.12 s | 2.46 s (0.9x) | 2.41 s (0.9x) | 2.07 s (1.0x) |

Each run records `gil_enabled`, `threads` and `match_seconds` in `recon.runs.stats`. The recon package uses
only the standard library plus psycopg (pure Python over libpq), so importing it leaves the GIL off;
`tests/test_runtime.py` fails if that changes.
