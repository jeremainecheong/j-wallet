# Stripe

## StripeEventsNotApplied

**Means.** Stripe sent an event (a charge succeeded, a refund failed) that has not been applied to our ledger yet. The event is
stored, so it is delayed, not lost. Events that Stripe could not deliver are fetched every 15 minutes.

**Confirm.** `SELECT stripe_event_id, type, received_at FROM integration.stripe_events WHERE applied_at IS NULL ORDER BY received_at LIMIT 20;`

**Do.**
1. Open `stripe-event-<event id>` in Temporal.
   - It does not exist: stripe-bridge could not reach Temporal. The sweeper starts it within a minute once both are up.
   - It is retrying: the last error says why. `caller may not use this method` means core refuses the orchestrator; see [CallerRefused](platform.md#callerrefused).
   - It failed: core refused the event as invalid. Fix the cause; the sweeper tries again.
2. All of one type: it may be a new kind of event that we do not handle yet. Compare with `Workflows::StripeEvent`.

**Never** set `applied_at` by hand. Reconciliation would find the difference later, without the reason.

## StripeUnavailable

**Means.** Over a fifth of our calls to Stripe fail with timeouts or server errors.

**Confirm.** [status.stripe.com](https://status.stripe.com), and **Services**, "Calls to Stripe". `refused` instead of `transient`
means an invalid key or request on our side.

**Do.** Stripe outage: no action needed. Wallet payments still work; card payments wait and complete automatically. Expect
[PaymentOutcomeUnknown](card-payments.md#paymentoutcomeunknown) to fire and then resolve. If Stripe is up, check the cluster's
outbound connection to `api.stripe.com`.
