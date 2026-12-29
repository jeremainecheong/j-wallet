# 0015. A savings pot is an account of its own

Status: accepted (2026-12-29)

## Context

Buyers want to put money aside in their wallet: for a trip, a rainy day, or the change from what they buy. The easy way is
to keep one balance and write down how much of it is "for Lisbon". Then every payment has to subtract that number, and
the first one that forgets spends the trip.

A pot is also a place to hide money. A bank can take a top-up back days later, and a wallet that owes money pays it from
whatever arrives. Neither may be dodged by moving the balance aside first.

## Decision

- **Each pot has its own ledger account**, which cannot go below zero. A deposit is a journal between two accounts of the
  same person. Payments never see pots, so there is nothing for them to forget and no work added to paying.
- **Money moves only between a pot and its own wallet.** Spending and sending go through the wallet, where limits,
  identity checks and debts already are.
- **Only money that is certain can be set aside.** The rule is the one for sending to people: not what a bank has yet to pay,
  and nothing while money is owed. Taking money out is always allowed, and pays a debt first.
- **Pots count towards what a wallet may hold.** They are stored value like the balance.
- **No interest.** Paying it would make jwallet a deposit taker. The app never suggests otherwise.
- **Round-ups are worked out from the payments, once a day.** Paying does no extra work and cannot fail because of a pot. The day's
  change moves as one deposit. If the balance is short, what there is moves and the rest is let go.
- **Names are private.** People name pots after private things, so the staff database role cannot read them. Staff still see
  the money in the ledger.

## Consequences

- A refund goes to the wallet, never back to a pot. The change that was set aside for a refunded purchase stays in the pot.
- A wallet may have 20 open pots, so the balance limit check and the savings page read a small, bounded number of accounts.
- Closing is final and gives the money back. A closed pot keeps its history.
- In the shared demo, visitors can move money in and out of pots but not name one: the next visitor would read it.
