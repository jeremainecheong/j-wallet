# Subscriptions

Core renews the subscriptions of shops' customers. A schedule (`subscriptions`, every minute) triggers it, with four parallel
lanes. A late renewal has no cost for anyone: a period starts when it is paid if a whole one was missed, and is never billed
twice. [ADR 0014](../architecture/0014-subscriptions-are-ordinary-orders.md) has the rules.

## SubscriptionsLate

**Means.** Work due more than 15 minutes ago has not been done: renewals, retries, reminders, cancellations.

**Confirm.** `SELECT status, count(*), min(due_at) FROM subscriptions.subscriptions WHERE due_at <= now() GROUP BY status;`

**Do.** Look at the `subscriptions` schedule in Temporal. Not running: the orchestrator or core is down. Running and always full
(each lane reports `due` as a multiple of 50 for its whole 50 seconds): more is due than one pass can process, which is normal on
the first of a month if the count is falling. If it is not falling, raise `LANES` in
`ruby/orchestrator/lib/jwallet/orchestrator/subscriptions.rb`.

## SubscriptionsSetAside

**Means.** Core raised an error on a subscription, postponed it for an hour so that the others could continue, and the error
occurred again. The cause is a bug or an invalid row, not a declined card, which is handled normally.

**Confirm.** Search the logs for `subscription.set_aside`, which has the id and the error, or
`SELECT id, status, period_end, due_at FROM subscriptions.subscriptions WHERE set_aside_at IS NOT NULL;`

**Do.** Fix the cause. The next hourly retry processes it automatically. The buyer has not been charged in the meantime. Never
change `due_at` or a charge by hand while its order is `APPROVED`: a card payment is with the bank.

## Charges after a cancellation

`SELECT number, status, tries, paid_at, order_id FROM subscriptions.charges WHERE subscription_id = '<id>' ORDER BY number;` and
the subscription's `canceled_at` and `ends`. A card payment already with the bank when they cancelled is still valid and pays for
that period. Otherwise the shop refunds the order like any other.
