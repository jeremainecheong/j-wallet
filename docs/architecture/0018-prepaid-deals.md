# 0018. Prepaid deals as orders

Status: accepted (2026-12-29)

## Context

"Pay $50, get $55" gives a regular a reason to come back. It also carries risks for customers: the credit expires on a date they
did not notice, the shop closes, or a refund is refused because "it was a deal". The design has to avoid all three.

## Decision

- **Valid only at the shop that sold it, which also funds the bonus.** jwallet never funds a bonus.
- **The shop is paid as the money is spent,** not on the day of the sale. Until then the whole value stands in the shop's `prepaid`
  account in the ledger, out of reach of payouts. If a shop stops trading, the money is still there to give back.
- **It never expires,** neither the amount paid nor the bonus.
- **A refund returns the unspent share of what was paid.** With $44 left of $55 that cost $50, that is $40. Spending the bonus
  first or last would favour one side; a proportional share is neutral.
- **Selling a deal is an ordinary order,** so cards, balances, fees, disputes and receipts need nothing new. It cannot be paid with
  prepaid money, a code or a reward, and earns no reward: paying with what it buys does.
- **Terms never change.** A shop stops a deal and makes another. Whoever bought it keeps what they have.
- **Limits.** At most four deals at a time, to keep the choice at the counter simple. $5 to $500, with a bonus of at most 50%,
  because a larger bonus suggests that the shop is short of cash. One buyer holds at most $1,000 at one shop.
- **Buying needs a signed-in buyer.** Otherwise the owner of the credit could not be identified later.
- **The prepaid pack holds the money** for deals and gift cards alike. The deals pack only decides what is on offer.

## Consequences

- Shops do not get the cash up front, which some would like. In return they get customers who are committed to coming back.
- The shop's Deals page always shows the unspent amount, so the liability is as visible as the sales.
