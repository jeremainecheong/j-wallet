# Card payments

## PaymentOutcomeUnknown

**Means.** We asked Stripe to charge a card and never heard the answer. The buyer may have been charged. The order is
held, so nobody can pay it twice.

**Confirm.** `SELECT id, order_id, stripe_payment_intent_id, amount, updated_at FROM payments.payment_attempts WHERE status = 'UNKNOWN' ORDER BY updated_at;`
Paste the attempt id into **Find a payment** to see where it stopped.

**Do.**
1. It normally settles by itself: from Stripe's webhook, or from the sweep that asks Stripe every five minutes. If
   [StripeEventsNotApplied](stripe-events.md#stripeeventsnotapplied) or [StripeUnavailable](stripe-events.md#stripeunavailable) also fires, fix that instead.
2. Run the sweep now: trigger `card-payment-sweeper`. Read the orchestrator's logs for the attempt.
3. Still unknown after an hour: look the PaymentIntent up in Stripe (search metadata for the attempt id). Whatever
   Stripe says is the outcome; re-deliver its event from the Stripe dashboard so that core applies it.

**Never** mark it failed because it is old, and never charge again.

## PaymentStuck

**Means.** A payment has waited 15 minutes in a state that should last seconds. `PENDING`: Stripe was never asked.
`CAPTURE_REQUESTED` or `CANCEL_REQUESTED`: Stripe was asked and we have no result.

**Confirm.** Open `card-payment-<attempt id>` in Temporal. No workflow means edge-api saved the payment but could not start it.

**Do.** Check the orchestrator and stripe-bridge-worker are up, then trigger `card-payment-sweeper`; it restarts what never started
and re-reads the rest from Stripe. A workflow that keeps failing shows its last error in Temporal.

## CardDeclineSpike

**Means.** More than half of at least 20 recent card payments were declined.

**Do.** Look at the codes: `SELECT failure_code, count(*) FROM payments.payment_attempts WHERE status = 'DECLINED' AND updated_at > now() - INTERVAL '1 hour' GROUP BY 1 ORDER BY 2 DESC;`
- Many small amounts, new accounts, one merchant: someone is testing stolen cards. Block the buyers or pause the merchant in the ops console.
- One code across all merchants, such as `processing_error`: check Stripe's status page and wait.
- Began with a release: roll back.
