# 0010. Resumable money workflows and a recovery sweep

Status: accepted (2026-12-29)

## Context

Core commits first and a Temporal workflow does the rest, so the two can come apart: the process that should start the workflow
dies, a run fails on an error it cannot handle, or Temporal loses it. The row in core then stays unfinished. Two sweepers covered
lost starts of card payments and refunds for a few days; nothing covered payouts, disputes, failed runs, or webhooks that Stripe
never managed to deliver.

Restarting is only safe if it cannot move money twice. Stripe forgets idempotency keys after about a day, so
"run the same steps again with the same key" stops being safe exactly when recovery matters most.

## Decision

- **Core's rows say what is unfinished**, not Temporal's history.
- **Every money workflow resumes.** Started at any time, it first reads what already exists (core's row, then
  the object at Stripe, by id or by our reference in its metadata) and continues from there. It creates
  something at Stripe only when it knows nothing was created.
- **One workflow id per piece of work** (`card-payment-<id>`, `refund-<id>`, the id stored on a payout,
  `dispute-<id>`), so two runs can never carry the same work.
- **One sweep** (`RecoverySweepWorkflow`, every 5 minutes) walks all unfinished rows, however old, and starts
  each one's workflow. Temporal refuses the start when one is running.
- **Workflows do not give up.** They back off (up to an hour) and keep asking; only Stripe's answer ends
  them. A run that fails on a configuration error shows as failed and is started again by the sweep.
- **Stripe's event list is compared with ours** every 15 minutes, and missing events are stored and applied
  like webhooks.

A declined card attempt is cancelled at Stripe before the order opens again, so a PaymentIntent we have given up
on can never be paid later. A decline heard from a webhook is only noted; the workflow does the closing.

A card attempt that Stripe has no record of, more than a day after the buyer started it, is marked as failed rather than charged:
a charge a day later would be unexpected.

## Consequences

- An outage of any length ends in the same state as no outage, without manual work.
- A new money workflow must be able to resume, and needs a class under `orchestrator/recovery/`.
- Workflow code that changes the order of steps needs `Temporalio::Workflow.patched`, because runs now live as
  long as the work does.
- The backfill reads Stripe about 3,000 times a month, out of the sandbox's 10,000.
- Payout events of connected accounts are not in the platform's list. Payout workflows poll for ten days after
  a payout is paid; a payout returned later than that is only learned from its webhook.
- `test/chaos/test_recovery.py` kills each kind of workflow at its most critical point and checks that it takes effect exactly
  once.
