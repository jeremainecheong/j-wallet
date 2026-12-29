# Stripe

## StripeEventsNotApplied

**Means.** Stripe told us something (a charge succeeded, a refund failed) and our books do not show it yet.
We have stored the event, so nothing is lost, only late. Events Stripe never managed to deliver are fetched every 15 minutes.

**Confirm.** `SELECT stripe_event_id, type, received_at FROM integration.stripe_events WHERE applied_at IS NULL ORDER BY received_at LIMIT 20;`

**Do.**
1. Open `stripe-event-<event id>` in Temporal.
   - It does not exist: stripe-bridge could not reach Temporal. The sweeper starts it within a minute once both are up.
   - It is retrying: the last error says why. `caller may not use this method` means core refuses the orchestrator; see [CallerRefused](platform.md#callerrefused).
   - It failed: core refused the event as invalid. Fix the cause; the sweeper tries again.
2. All of one type: we may not handle a new kind of event. Compare with `Workflows::StripeEvent`.

**Never** set `applied_at` by hand. Reconciliation would find the difference later, without the reason.

## StripeUnavailable

**Means.** Over a fifth of our calls to Stripe fail with timeouts or server errors.

**Confirm.** [status.stripe.com](https://status.stripe.com), and **Services**, "Calls to Stripe". `refused` instead of `transient` means a bad key or request: ours to fix.

**Do.** Stripe's outage: nothing. Wallet payments still work; card payments wait and finish by themselves. Expect
[PaymentOutcomeUnknown](card-payments.md#paymentoutcomeunknown) to follow and to clear. If Stripe is fine, check the cluster's way out to `api.stripe.com`.
