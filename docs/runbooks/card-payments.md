# Card payments

## PaymentOutcomeUnknown

**Means.** We asked Stripe to charge a card and did not receive a response. The buyer may have been charged. The order is locked,
so it cannot be paid twice.

**Confirm.** `SELECT id, order_id, stripe_payment_intent_id, amount, updated_at FROM payments.payment_attempts WHERE status = 'UNKNOWN' ORDER BY updated_at;`
Paste the attempt id into **Find a payment** to see where it stopped.

**Do.**
1. It normally resolves automatically: through Stripe's webhook, or through its workflow, which keeps querying Stripe. Every five
   minutes `recovery-sweep` starts that workflow again if it was lost. If
   [StripeEventsNotApplied](stripe-events.md#stripeeventsnotapplied) or [StripeUnavailable](stripe-events.md#stripeunavailable)
   also fires, fix that instead.
2. Open `card-payment-<attempt id>` in Temporal: its last error says why there is no response. To start a lost one now, trigger
   `recovery-sweep`.
3. Still unknown after an hour: look the PaymentIntent up in Stripe (search metadata for the attempt id). Whatever
   Stripe says is the outcome, and the workflow records it as soon as it can read it; see [stuck-money-work](stuck-money-work.md).

A declined payment is cancelled at Stripe before the order opens again, so the decline can take a moment to show.

**Never** mark it failed because it is old, and never charge again.

## PaymentStuck

**Means.** A payment has waited 15 minutes in a state that should last seconds. `PENDING`: Stripe was never asked.
`CAPTURE_REQUESTED` or `CANCEL_REQUESTED`: Stripe was asked and we have no result.

**Confirm.** Open `card-payment-<attempt id>` in Temporal. No workflow means edge-api saved the payment but could not start it.

**Do.** Check the orchestrator and stripe-bridge-worker are up, then wait five minutes or trigger `recovery-sweep`; it starts
workflows that were never started, and each workflow reads the status from Stripe. A payment that Stripe has no record of after a
day is marked as failed, not charged. A workflow that keeps failing shows its last error in Temporal.

## CardDeclineSpike

**Means.** More than half of at least 20 recent card payments were declined.

**Do.** Look at the codes: `SELECT failure_code, count(*) FROM payments.payment_attempts WHERE status = 'DECLINED' AND updated_at > now() - INTERVAL '1 hour' GROUP BY 1 ORDER BY 2 DESC;`
- Many small amounts, new accounts, one merchant: card testing with stolen cards. Pause the shop's payments with
  [`bin/restrict`](README.md#stop-a-buyer-or-a-shop), and stop the buyers from topping up or sending money.
- One code across all merchants, such as `processing_error`: check Stripe's status page and wait.
- Started with a release: roll back.
