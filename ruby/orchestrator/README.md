# <picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/icons/repeat-dark.svg"><img src="../../docs/images/icons/repeat-light.svg" width="26" alt=""></picture> orchestrator

Temporal workflows and activities for core, on the `jwallet-core` task queue. Plain Ruby; database
activities use Sequel through `jwallet-shared`.

| Workflow | What it does |
| --- | --- |
| `Ping` | Smoke test that the worker can reach Temporal |
| `LedgerIntegrity` | Queues a `ledger_integrity` run in `recon.runs` (once per workflow id), waits for the Python recon worker to finish it, and returns how many `recon.exceptions` it raised. Fails if the run fails or is not finished in 30 minutes. |
| `StripeMatch` | Same handoff for a `stripe_match` run (Stripe reconciliation over the last 7 days); returns the open exceptions that run raised or still sees. |
| `RecoverySweepWorkflow` | Walks every unfinished card payment, refund, payout and dispute in core and starts its workflow if none is running; ends checkouts that were approved but never paid. One class per kind in `lib/jwallet/orchestrator/recovery/`. See [ADR 0010](../../docs/architecture/0010-resumable-workflows-and-one-recovery-sweep.md). |
| `InvoiceReminders` | Has core queue the shop invoice and quote reminder emails that are due, a batch at a time. |
| `StatusCheck` | Every minute: checks the public endpoints, reads the firing alerts and reports to core, which updates the public status page ([runbook](../../docs/runbooks/status-page.md)). |
| `PersonalDataSweep` | Hourly: core deletes accounts whose two-week waiting period is over and removes expired data; then each deleted buyer is deleted at Stripe ([runbook](../../docs/runbooks/personal-data.md)). |

Schedules live in `lib/jwallet/orchestrator/schedules.rb`. `bin/schedules` creates or updates them and is
safe to re-run. The ledger integrity check runs every `LEDGER_INTEGRITY_EVERY_SECONDS` (default 3600), Stripe reconciliation
every `STRIPE_MATCH_EVERY_SECONDS` (default 3600), the recovery sweep every `RECOVERY_SWEEP_EVERY_SECONDS` (default 300), invoice
reminders every `INVOICE_REMINDERS_EVERY_SECONDS` (default 600), and none overlaps itself.

## Running locally

```sh
make up migrate seed                                     # from the repo root
cd python && uv run jwallet-recon                        # Python worker that does the check
cd ruby/orchestrator && bin/worker                       # Ruby worker
cd ruby/orchestrator && bin/schedules                    # create the schedule
temporal schedule trigger --schedule-id ledger-integrity # run one now (or use the UI on :8233)
```

Specs: `bundle exec rspec`. Activity specs need `DATABASE_URL`; workflow specs use Temporal's
time-skipping test server, which the SDK downloads on first use.
