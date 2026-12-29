# Refunds, payouts and disputes

## RefundStuck

**Means.** We promised a buyer a refund over a day ago and Stripe has not confirmed it.

**Confirm.** `SELECT id, order_id, amount, stripe_refund_id, created_at FROM payments.refunds WHERE status = 'PENDING' ORDER BY created_at;`

**Do.** With a `stripe_refund_id`, look it up in Stripe: `pending` is normal for some banks, `succeeded` or `failed` means we
missed the event, so re-deliver it. Without one, Stripe was never asked: trigger `refund-sweeper`, which uses the same idempotency key.

## PayoutStuck

**Means.** `PENDING` for two hours: the transfer to the merchant never started. `TRANSFERRED` for five days: the money
left us and has not reached their bank.

**Confirm.** `SELECT id, merchant_id, status, amount, updated_at FROM funds.payouts WHERE status IN ('PENDING', 'TRANSFERRED') ORDER BY updated_at;`

**Do.** `PENDING`: open the payout's workflow in Temporal; its last error says why (usually the merchant's Stripe account needs
information). `TRANSFERRED`: look the payout up on the connected account in Stripe. Tell the merchant when you know.

## PayoutFailed

**Means.** The bank refused the payout and the amount has not gone back to the merchant's balance, so they can neither
receive nor see it.

**Do.** The payout workflow releases it by itself. Find why it did not in Temporal, fix that, and let the workflow
finish. Ask the merchant to correct their bank details before the next payout.

## DisputeDeadline

**Means.** A buyer's bank is taking money back, no evidence has been sent, and under three days are left. Without evidence it is lost.

**Do.** Ops console, Disputes, sorted by deadline. Ask the merchant for evidence, or submit what we have. If the merchant wants to give up, close the
dispute so that the fee is final.
