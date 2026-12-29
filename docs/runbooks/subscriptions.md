# Subscriptions

Core renews what shops' customers subscribed to. A schedule (`subscriptions`, every minute) asks it to, in four lanes side by side.
Nobody loses anything by a late renewal: a period begins when it is paid if a whole one was missed, and is never billed twice.
[ADR 0014](../architecture/0014-subscriptions-are-ordinary-orders.md) has the rules.

## SubscriptionsLate

**Means.** Something was due more than 15 minutes ago and has not happened: renewals, second tries, reminders, endings.

**Confirm.** `SELECT status, count(*), min(due_at) FROM subscriptions.subscriptions WHERE due_at <= now() GROUP BY status;`

**Do.** Look at the `subscriptions` schedule in Temporal. Not running: the orchestrator or core is down. Running and always full
(each lane reports `due` as a multiple of 50 for its whole 50 seconds): more is due than one pass can do, which is fine on the first of a month if the
count is falling. If it is not falling, raise `LANES` in `ruby/orchestrator/lib/jwallet/orchestrator/subscriptions.rb`.

## SubscriptionsSetAside

**Means.** Core raised an error on a subscription, put it off for an hour so the others could go on, and it has happened again since. It is a
bug or a broken row, not a refused card: those are handled.

**Confirm.** Search the logs for `subscription.set_aside`, which has the id and the error, or
`SELECT id, status, period_end, due_at FROM subscriptions.subscriptions WHERE set_aside_at IS NOT NULL;`

**Do.** Fix the cause. The next hourly try picks it up by itself. The buyer has been charged nothing meanwhile. Never change `due_at` or a
charge by hand while its order is `APPROVED`: a card payment is with the bank.

## A buyer says they were charged after cancelling

`SELECT number, status, tries, paid_at, order_id FROM subscriptions.charges WHERE subscription_id = '<id>' ORDER BY number;` and the
subscription's `canceled_at` and `ends`. A card payment already with the bank when they cancelled still counts, and gives them that period.
Otherwise the shop refunds the order like any other.
