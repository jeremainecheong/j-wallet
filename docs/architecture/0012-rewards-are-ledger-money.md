# 0012. Rewards are money the shop has set aside

Status: accepted (2026-12-29)

## Context

A shop can reward regulars: every Nth visit up to an amount, or a percentage back. A loyalty scheme is often a
counter of points beside the payment system. Points drift from the money: a refunded purchase keeps its points, two
checkouts spend the same reward, and nobody knows what the outstanding rewards are worth.

A sale paid from a jwallet balance costs the shop much less than a card. That saving is what pays for the reward.

## Decision

- **An earned reward is a ledger balance.** Earning moves money from the shop's pending balance to its own `rewards`
  account, in the same transaction as the payment. What a shop owes in rewards is always that balance, and the hourly
  integrity check compares it with the members' credit.
- **The shop pays, never jwallet.** Using a reward moves the money back to the shop as part of the sale. The customer pays the rest, and the
  fee and the next reward are worked out on that rest only.
- **Only whole purchases from a balance count.** Card and split payments neither earn nor use rewards: the card fee
  would eat what pays for them. The offer to the customer says so.
- **Credit belongs to one shop.** It cannot be sent, withdrawn or spent elsewhere, so it is a discount and not stored money.
- **The price is agreed first.** Checkout sends the exact reward it showed. If it changed meanwhile, core refuses and
  the customer sees the new amount; nobody pays more than the button said.
- **Refunds undo in reverse.** The money the customer paid goes back first, the reward they used last. What the purchase
  earned is taken back once what is left of it no longer earns that. If it was spent already, the next rewards make up for it.
- **A shop cannot be farmed.** A stamp needs a smallest purchase, and a reward may not be worth more than those purchases
  together, so filling a card with tiny orders never pays.
- **Rewards end after the last visit**, not after the day they were earned, so a regular never loses one. The recovery sweep returns
  ended credit to the shop. Percentages round down to the cent.

## Consequences

- Changing or stopping an offer never touches what customers have earned.
- A payment takes one more lock (the customer's membership at that shop), after the wallet and before ledger balances.
- Rewards cannot be moved between shops or paid out, and there is no points currency to value.
- In the shared demo, visitors can earn and use rewards, but not change a shop's offer: the next visitor would find it changed.
