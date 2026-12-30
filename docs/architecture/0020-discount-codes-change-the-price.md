# 0020. A discount code changes the price, not the money

Status: accepted (2026-12-29)

## Context

Shops want codes: 20% off on a slow day, $5 off a first order, the first 200 customers only. A code could be a payment
the shop makes to itself, or a lower price. It also has to work with tips, rewards, refunds and fees without anyone
paying a price they did not see.

## Decision

- **A code lowers the order's amount.** Nothing goes in the ledger for it. Fees, refunds, disputes, rewards and payouts
  all start from what the customer paid, so none of them needs to know about codes. The order keeps the code and what
  it took off, and `amount + discount` is the price before it.
- **One place changes the price** of an open order: `Orders.reprice!`.
- **One code per order.** It never touches a tip and always leaves at least 50 cents to pay. Percentages round down to the cent.
- **The code comes first, then the reward.** A reward is worked out on, and capped at, the price after the code.
- **A use is counted when a payment starts** and given back if that payment falls through, in the same transaction as
  the payment, so 200 uses are never 201. A refund does not give a use back.
- **The price is agreed first.** Checkout sends the amount it showed. If a code ended or the price changed meanwhile,
  core refuses, the code comes off, and the customer sees the new amount before paying it.
- **A code's terms never change.** A shop stops a code and makes another, so "20% off" always means what it meant when
  the order was paid. A stopped code's name can be used again.
- **Once per customer needs an account**, because a card or an email address is not a person.

## Consequences

A shop's reports show sales after discounts; what codes took off is on the discounts page and on its own line in the
till's day. Two codes cannot be combined.
