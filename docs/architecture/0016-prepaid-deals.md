# 0016. A deal is an order that sells money to spend at one shop

Status: accepted (2026-12-29)

## Context

"Pay $50, get $55" gives a regular a reason to come back. It is also where customers get hurt: the money runs out on a date nobody
read, the shop closes, or a refund is refused because "it was a deal". We want the reason to come back without any of that.

## Decision

- **Only the shop that sold it takes it, and that shop pays for the extra.** jwallet never funds a bonus.
- **The shop is paid as the money is spent,** not on the day of the sale. Until then the whole value stands in the shop's `prepaid`
  account in the ledger, out of reach of payouts. If a shop stops trading, the money is still there to give back.
- **It never runs out,** neither what was paid nor the extra.
- **A refund returns the unspent share of what was paid.** With $44 left of $55 that cost $50, that is $40. Spending the extra first or
  last would favour one side; the same share of both favours neither.
- **Selling a deal is an ordinary order,** so cards, balances, fees, disputes and receipts need nothing new. It cannot be paid with
  prepaid money, a code or a reward, and earns no reward: paying with what it buys does.
- **Terms never change.** A shop stops a deal and makes another. Whoever bought it keeps what they have.
- **Limits.** Four deals at a time, because people choose at a counter. $5 to $500, and at most half as much again, because a larger
  bonus is a shop in need of cash. One buyer holds at most $1,000 at one shop.
- **Buying needs a signed-in buyer.** Otherwise nobody could say later whose money it is.
- **The prepaid pack holds the money** for deals and gift cards alike. The deals pack only decides what is on offer.

## Consequences

- Shops do not get the cash up front, which some would like. They get customers who have already decided to come back.
- The shop's Deals page always shows what is still to be spent, so the promise is as visible as the sales.
