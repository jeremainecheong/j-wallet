# 0014. Subscriptions as recurring orders

Status: accepted (2026-12-29)

## Context

Shops want to sell products that renew automatically: a monthly coffee pass, a weekly veg box. Stripe Billing could do it, but
only for cards. The point of jwallet is that paying from the balance costs a shop less, and Stripe cannot charge that. We use
Stripe Billing for what shops pay us (ADR 0008), and it stays separate.

## Decision

- **Each period has one charge and one order.** The order is paid by the same code as any other, from the balance or by card.
  Fees, receipts, refunds, disputes, rewards and payouts need no special handling, and there is no new kind of journal.
- **The subscription is updated in the payment's transaction.** Orders tells the subscriptions pack when one of its orders is paid
  or refused. There is no state in which the money moved and the subscription does not know.
- **Core holds one time per subscription, `due_at`: when it must next act.** A schedule asks core every minute to do what is due.
  A Temporal workflow per subscription would hold a year of state for each one, outside the database that is the source of truth.
  While a card payment is under way `due_at` is empty and the outcome sets it, so nothing can be charged twice.
- **Terms never change.** A new price is a new plan. Whoever joined pays what they agreed to.
- **Periods are counted from the day of joining**, so the 31st comes back after February. If a whole period went by unbilled, it is skipped.
- **Failed payments.** Retried after 1, 3, 5 and 7 days (1, 3 and 5 on weekly plans) while the buyer keeps access. Then the
  subscription ends and nothing is owed. Cards that cannot succeed (expired, stolen, or requiring the buyer) are not retried,
  because card networks fine that.
- **Cancelling is as easy as joining.** It takes one step, applies when the paid period ends, and can be undone until then.
  Trials, pauses and long periods are announced before they turn into a payment. This follows the card networks' rules and the
  consumer laws of the US and EU.
- **The buyer sends the amount they saw**, as with rewards. Core rejects a different one.
- **A disputed payment ends the subscription**: charging that card again makes a second dispute.

- **The shop sees who subscribed.** Joining is an agreement with that shop, and the page says so before the button, so ADR 0013
  holds: name and email show on that subscription, and nowhere else.

A plan may include something to use, such as one coffee a day (`subscriptions.uses`, migration 0321). A use is counted
from the start of the day or period it falls in, under a lock on the subscription, so two phones cannot use the same one.
It moves no money, so it is not in the ledger.

## Consequences

- A renewal is spending but not a visit, so somebody whose pass renews while they stay away still counts as lapsed.
- Renewals earn rewards but never spend them: the buyer is not present to confirm.
- Banks are told which payments start a series and which belong to one (`setup_future_usage`, `off_session`).
- A shop that cannot take payments does not lose its subscribers: renewals wait up to 14 days.
- Ending a plan marks its subscriptions due, and the schedule tells each person; there is no long request.
- Switching plans (`Subscriptions::Switch`, migration 0322) never makes the shop or jwallet owe the buyer money. A switch today begins a
  new period of the new plan, and what was paid for and not used comes off its price: by the days left (today counts) or by the share left of
  what the plan includes, whichever is less, and less anything refunded. The price stays on the order as what was really paid, so fees,
  tax, refunds, rewards and payouts need nothing new. If less than $1 would be due it is not offered, and the switch waits for the period's end.
- The buyer sends back the amount they were shown; another amount is refused. The old plan stays until the new one is paid.
- A shop offers each plan to its members on purpose (`switchable`), since a plan may be meant only for those with its link.
