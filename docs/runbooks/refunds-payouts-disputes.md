# Refunds, payouts and disputes

## RefundStuck

**Means.** A refund was created over a day ago and Stripe has not confirmed it.

**Confirm.** `SELECT id, order_id, amount, stripe_refund_id, created_at FROM payments.refunds WHERE status = 'PENDING' ORDER BY created_at;`

**Do.** With a `stripe_refund_id`, look it up in Stripe: `pending` is normal for some banks, `succeeded` or `failed` means
we have not applied its event yet; missed events are fetched every 15 minutes, so see [StripeEventsNotApplied](stripe-events.md#stripeeventsnotapplied).
Without one, Stripe was never asked: `recovery-sweep` starts the refund's workflow within five minutes, and it looks for an existing refund before it makes one.

## PayoutStuck

**Means.** `PENDING` for two hours: the transfer to the merchant never started. `TRANSFERRED` for five days: the money
left us and has not reached their bank.

**Confirm.** `SELECT id, merchant_id, status, amount, updated_at FROM funds.payouts WHERE status IN ('PENDING', 'TRANSFERRED') ORDER BY updated_at;`

**Do.** `PENDING`: open the payout's workflow in Temporal. `AWAITING_FUNDS` is normal: it waits up to a week for card money to
arrive at Stripe. Otherwise its last error says why (usually the merchant's Stripe account needs information). A lost workflow
is started again by `recovery-sweep`. `TRANSFERRED`: look the payout up on the connected account in Stripe. Tell the merchant when you know.

## A shop asks why it cannot be paid now

The payouts page shows the shop the reason, and `Payouts::Options` (`ruby/core/packs/funds`) decides it: bank details changed less
than a day ago, a payout still being sent, or, for instant only, a bank account no regular payout has reached yet, more than two
open disputes, or the day's limit. These waiting periods protect against account takeover, so never remove one manually.

An instant payout that the bank rejects is automatically sent as a standard one, and its fee is returned to the balance:
`requested_method` stays `INSTANT`, `method` becomes `STANDARD`, and `instant_failure_code` says why.

## PayoutFailed

**Means.** The bank refused the payout and the amount has not gone back to the merchant's balance, so they can neither
receive nor see it.

**Do.** The payout workflow normally returns it automatically. Find why it did not in Temporal and fix that; `recovery-sweep` then
finishes it. Ask the merchant to correct their bank details before the next payout.

## DisputeDeadline

**Means.** A buyer has disputed a payment, no evidence has been sent, and fewer than three days are left. Without evidence the
dispute is lost.

**Do.** Ops console, Disputes, sorted by deadline. The shop answers from its own dashboard, so ask it for evidence first. An hour
before the deadline the workflow automatically submits the draft if there is one. To act for the shop:

```sh
temporal workflow signal -w dispute-<Stripe dispute id> --name submit_evidence --input '{"actor":"you@example.com"}'
temporal workflow signal -w dispute-<Stripe dispute id> --name accept --input '{"actor":"you@example.com","reason":"shop gave up"}'
```

Accepting a dispute is final: the money is lost.
