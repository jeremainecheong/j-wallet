# How the books work

Every cent jwallet knows about is in one double-entry ledger. A **journal** is one event, such as a sale. Its **postings** say
which accounts it changed and by how much, and always add up to zero: money is never made or lost, only moved.

## One sale, all the way to the bank

A customer pays $50.00 by card at a shop on the Starter plan. The shop pays 3.3% + 30¢, and Stripe takes 2.9% + 30¢ of that.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/books-dark.svg"><img src="../images/books-light.svg" width="100%" alt="A fifty dollar sale as six journals: card_capture, stripe_settlement, funds_release, payout_initiated, payout_transferred and payout_paid. Each adds up to zero. The shop's bank receives 48.05 dollars and the platform keeps 20 cents."></picture>

Read down a column to follow one account. Every account the money passes through ends at zero again. What stays is 20¢ at
Stripe: the $1.95 we earned less the $1.75 we paid.

**About the signs.** An account we owe to somebody is positive, such as a shop's balance. What we hold ourselves is negative,
such as our money at Stripe. That is why a sale starts with −50.00: Stripe holds $50.00 for us, and we owe $48.05 of it.

## The accounts

| Owner | Account | Holds |
| --- | --- | --- |
| A customer | `available` | Their balance |
| | `held` | The balance's part of a payment that is still under way |
| | `pot` | One savings pot |
| | `owed` | What they owe after a bank took a top-up back |
| A shop | `pending`, `available` | Sales on hold for a while, then ready to pay out |
| | `reserve` | Kept back for a while in case of refunds and disputes |
| | `payout_in_transit` | On its way to the bank |
| | `prepaid` | Gift cards and deals sold, and not spent yet |
| The platform | `stripe_pending`, `stripe_available` | Our money at Stripe, before and after it settles |
| | `connect_balances` | Transferred to shops' Stripe accounts, and not yet at their banks |
| | `fee_revenue`, `stripe_fees` | What we earned, and what Stripe charged |

These are the main ones. A shop's rewards, disputes and bank top-ups have accounts of their own.

## Sealed

"Nobody changes the past" is easy to say about one's own database. So every journal also goes into a log that can only grow, and whoever
paid or was paid can check on their own device that their entry is in it and that it was never rewritten.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/sealed-dark.svg"><img src="../images/sealed-light.svg" width="100%" alt="The sealed log. Core commits a payment and is done. The database's changefeed tells a separate process, core-ledger-log, which adds the journal as the next leaf of a Merkle tree and signs the new root. A proof for one payment is the hashes beside its way to the root. A customer's device, a nightly check in Python and, if wanted, a public log hold it to that."></picture>

It does not prevent a change, it makes one show. [How it works, what it cannot do, and the post by Stripe that started
it](0023-the-books-are-sealed.md).

## The tables

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/tables-dark.svg"><img src="../images/tables-light.svg" width="100%" alt="Entity relationship diagram of the money tables in CockroachDB. An order has funding plans and payment attempts; a payment and a refund each point at a journal; a journal has postings that add up to zero; each posting belongs to a ledger account, which has one balance row and, for accounts without a lower limit, 16 shards. Each wallet has a ledger account, each payout a journal, the outbox and idempotency rows are saved in the same transactions, and every journal is sealed as an entry of a log that only grows."></picture>

- **Nothing is edited.** The database refuses to change or delete a journal or posting. A mistake is put right by a new
  journal that points at the old one.
- **Amounts are whole cents,** never fractions.
- **Balances are kept, not worked out.** They change in the same transaction as the postings. Accounts that take part in every
  payment, such as our fees, are spread over 16 rows so that payments do not wait for each other. `Ledger.balance` adds them up.
- **A payout claims its postings,** each once. That is how a payout can list every sale in it.
- **Somebody else checks.** Every hour `recon` adds up all of it, then compares it with Stripe's own records. What does not
  match becomes an open question for a person ([what to do](../runbooks/stripe-reconciliation-exception.md)).

The code is in [`packs/ledger`](../../ruby/core/packs/ledger), and the order in which things are locked is in
[core's README](../../ruby/core/README.md#concurrency-rules).
