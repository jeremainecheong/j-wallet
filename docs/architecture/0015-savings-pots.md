# 0015. Savings pots as separate accounts

Status: accepted (2026-12-29)

## Context

Buyers want to put money aside in their wallet: for a trip, a rainy day, or the change from what they buy. The simplest way is to
keep one balance and record how much of it is reserved, for example "for Lisbon". Then every payment has to subtract the reserved
amount, and any code path that misses this check spends the savings.

Pots must also not be a way to avoid debts. A bank can reverse a top-up days later, and a wallet that owes money repays it from
the next money that arrives. Moving the balance to a pot must not prevent either.

## Decision

- **Each pot has its own ledger account**, which cannot go below zero. A deposit is a journal between two accounts of the same
  person. Payments never read pots, so no payment code has to check them and payments do no extra work.
- **Money moves only between a pot and its own wallet.** Spending and sending go through the wallet, where limits,
  identity checks and debts already are.
- **Only settled money can be moved to a pot.** The rule is the one for sending to people: not what a bank has yet to pay, and
  nothing while money is owed. Taking money out is always allowed, and pays a debt first.
- **Pots count towards what a wallet may hold.** They are stored value like the balance.
- **No interest.** Paying it would make jwallet a deposit taker. The app never suggests otherwise.
- **Round-ups are computed once a day from the payments.** Paying does no extra work and cannot fail because of a pot. The day's
  round-ups move as one deposit. If the balance is too low, the available amount moves and the rest is dropped.
- **Names are private.** People name pots after private things, so the staff database role cannot read them. Staff still see
  the money in the ledger.

## Consequences

- A refund goes to the wallet, never back to a pot. The change that was set aside for a refunded purchase stays in the pot.
- A wallet may have 20 open pots, so the balance limit check and the savings page read a small, bounded number of accounts.
- Closing is final and gives the money back. A closed pot keeps its history.
- In the shared demo, visitors can move money in and out of pots but not name one: the next visitor would read it.
