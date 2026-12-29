# 0014. A subscription is a calendar that makes ordinary orders

Status: accepted (2026-12-29)

## Context

Shops want to sell what renews by itself: a monthly coffee pass, a weekly veg box. Stripe Billing could do it, but only
for cards. The point of jwallet is that paying from the balance costs a shop less, and Stripe cannot charge that. We use Stripe Billing
for what shops pay us (ADR 0008), and it stays separate.

## Decision

- **One period is one charge is one order.** The order is paid by the same code as any other, from the balance or by card. Fees,
  receipts, refunds, disputes, rewards and payouts work with nothing of their own, and no new kind of journal exists.
- **The subscription moves in the payment's transaction.** Orders tells the subscriptions pack when one of its orders is paid or refused. There is no state
  in which the money moved and the subscription does not know.
- **Core holds one time per subscription, `due_at`: when it must next act.** A schedule asks core every minute to do what is due. A Temporal workflow
  per subscription would hold a year of state for each one, outside the database that has the truth. While a card payment is under way
  `due_at` is empty and the outcome sets it, so nothing can be charged twice.
- **Terms never change.** A new price is a new plan. Whoever joined pays what they agreed to.
- **Periods are counted from the day of joining**, so the 31st comes back after February. If a whole period went by unbilled, it is skipped.
- **Refusals.** Tried again after 1, 3, 5 and 7 days (1, 3 and 5 on weekly plans) while the buyer keeps what they have, then it ends and
  nothing is owed. Cards that can never work (expired, stolen, needs the buyer) are not tried again; card networks fine that.
- **Leaving is as easy as joining.** One step, effective when the paid period ends, and it can be taken back until then. Trials, pauses and
  long periods are announced before they turn into a payment. This follows the card networks' rules and the consumer laws of the US and EU.
- **The buyer sends the amount they saw**, as with rewards. Core refuses another one.
- **A disputed payment ends the subscription**: charging that card again makes a second dispute.

- **The shop sees who subscribed.** Joining is an agreement with that shop, and the page says so before the button, so ADR 0013
  holds: name and email show on that subscription, and nowhere else.

A plan may include something to use, such as one coffee a day (`subscriptions.uses`, migration 0321). A use is counted
from the start of the day or period it falls in, under a lock on the subscription, so two phones cannot use the same one.
It moves no money, so it is not in the ledger.

## Consequences

- A renewal is spending but not a visit, so somebody whose pass renews while they stay away still counts as lapsed.
- Renewals earn rewards but never spend them: nobody is there to agree.
- Banks are told which payments start a series and which belong to one (`setup_future_usage`, `off_session`).
- A shop that cannot take payments does not lose its subscribers: renewals wait up to 14 days.
- Ending a plan marks its subscriptions due, and the schedule tells each person; there is no long request.
- Changing plan in the middle of a period (proration) is not built: leave one, join another.
