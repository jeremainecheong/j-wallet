# Stuck payments, refunds, payouts and disputes

A payment, refund, payout or dispute that does not progress normally needs no manual action: `recovery-sweep` restarts its
workflow within five minutes, and the workflow keeps querying Stripe until it has a result.

## Is recovery running?

```sh
temporal schedule describe --schedule-id recovery-sweep     # last runs, and whether it is paused
temporal workflow list --query "WorkflowType='RecoverySweepWorkflow' AND ExecutionStatus='Failed'"
```

A run returns `{sweep: {found, resumed}}`. `found` counts unfinished rows, most of them normal. `resumed` counts the workflows it
had to start: above zero for one run after a crash is normal, above zero on every run means the same work fails again and again. A
failed run names the sweep that failed; the others still ran.

## Finding the workflow and the cause

| Work | Workflow id |
| --- | --- |
| Card payment, top-up | `card-payment-<attempt id>` |
| Refund | `refund-<refund id>` |
| Payout | `workflow_id` in `funds.payouts` |
| Dispute | `dispute-<Stripe dispute id>` |

`temporal workflow describe -w <id>` shows what it is waiting for or what it last failed on.

| Symptom | Cause | Action |
| --- | --- | --- |
| Running, retrying a Stripe call with `StripeTransient` | Stripe is unavailable | None; it continues when Stripe is back |
| Failing with `StripeAuthentication` or `StripePermission` | Our key is wrong or lacks a permission | Fix the key and restart stripe-bridge; the sweep does the rest |
| `last_error` says Stripe does not know the PaymentIntent | Core and the Stripe account do not belong together | Check which account the key is for. Do not create the payment again |
| Payout fails with `StripeReferenceMismatch` | Stripe has a payout of ours with another amount | A person must compare the two; see the reconciliation runbook |
| `integration.stripe_events` with a high `dispatch_attempts` | One event cannot be applied | Look at the failed `stripe-event-<id>` workflow; it is tried again every 6 hours |

To retry immediately: `temporal schedule trigger --schedule-id recovery-sweep`.

Never repeat a charge, refund, transfer or payout by hand to unstick it.
