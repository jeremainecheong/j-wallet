# 0012. Rewards as ledger money instead of points

Status: accepted (2026-12-29), extended the same day from balance payments to every way of paying

## Context

A shop can reward regulars: every Nth visit up to an amount, or a percentage back. A loyalty scheme is often a
counter of points beside the payment system. Points drift from the money: a refunded purchase keeps its points, two
checkouts spend the same reward, and nobody knows what the outstanding rewards are worth.

The purpose of rewards is to bring first-time customers back. Most first visits are paid by card, often without an account, so a
reward that requires a wallet balance would miss its target group.

## Decision

- **An earned reward is a ledger balance.** Earning moves money from the shop's pending balance to its own `rewards`
  account, in the same transaction as the payment. What a shop owes in rewards is always that balance, and the hourly
  integrity check compares it with the members' credit, held or not.
- **The shop pays, never jwallet.** Using a reward moves the money back to the shop as part of the sale. The customer pays the
  rest, and the fee and the next reward are calculated only on that remainder.
- **Every way of paying earns, once per order**, at the till, checkout and payment links: balance, card, [prepaid
  money](0017-prepaid-money-is-owed.md), or a mix. Buying a gift card is not a visit; spending it is. An authorised card earns
  when it is captured. The shop's rewards page shows the total cost of the offer including the card fee.
- **A reward can be used from a balance or with a card.** With a card it is held first, on the membership, so two checkouts cannot
  spend it. If the card is declined or the attempt ends, it is free again. If the card pays, the reward becomes a payment row of its
  own (`REWARD`, no fee), so card figures stay exactly what the card processor charged. A card must still pay at least 50
  cents, its minimum. A split payment and a card that is only authorised cannot use one.
- **Someone without an account can keep what they earned.** The earning waits on the order for 30 days. The paid screen takes an
  email: with an account it is credited at once, otherwise when someone signs in with that address, which proves it is
  theirs. Claiming needs the payer's own token, so knowing an order's number is not enough. The shop sets
  the money aside only when it is claimed, so an unclaimed reward costs nothing.
- **Credit belongs to one shop.** It cannot be sent, withdrawn or spent elsewhere, so it is a discount and not stored money.
- **The customer confirms the exact price.** Checkout sends the reward it displayed. If it has changed since, core rejects the
  request and the customer sees the new amount, so nobody pays more than the amount shown.
- **Refunds are applied in reverse order.** The money the customer paid is refunded first and the reward they used last. What the
  purchase earned is taken back once what is left of it no longer earns that. If it was spent already, the next rewards make up
  for it. A card refund that fails undoes this again. A disputed card takes back what it earned while the money is held, and gives
  it again if the shop wins.
- **Abuse is limited.** A stamp requires a minimum purchase, and a reward cannot be worth more than those purchases together, so
  many tiny orders never make a profit. The shop funds its own rewards, so paying itself gains nothing and costs it the card fees.
- **Expiry counts from the last visit**, not from the day a reward was earned, so a regular never loses one. The recovery sweep
  returns expired credit to the shop. Percentages round down to the cent.

## Consequences

- Changing or stopping an offer never touches what customers have earned.
- The email a reward is kept for is personal data (`rewards.visits.claim_email`), and goes once the reward is claimed or lapses.
- A payment takes one more lock (the customer's membership at that shop), after the wallet and before ledger balances.
- Rewards cannot be moved between shops or paid out, and there is no points currency to value.
- In the shared demo, visitors can earn and use rewards, but not change a shop's offer: the next visitor would find it changed.
