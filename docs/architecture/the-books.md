# Ledger

jwallet uses one double-entry ledger. A **journal** records one event, such as a sale. Its **postings** record
which accounts changed and by how much, and always sum to zero.

## Example: a $50 sale

A customer pays $50.00 by card at a shop on the Starter plan. The shop pays 3.3% + 30¢, and Stripe takes 2.9% + 30¢ of that.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/books-dark.svg"><img src="../images/books-light.svg" width="100%" alt="A fifty dollar sale as six journals: card_capture, stripe_settlement, funds_release, payout_initiated, payout_transferred and payout_paid. Each row sums to zero. At the end every intermediate account is back at zero, the shop's bank has $48.05, and the platform has earned $1.95 and paid Stripe $1.75, leaving 20 cents."></picture>

Each column is one account. Accounts that money only passes through return to zero. The remaining 20¢ at
Stripe is the $1.95 we earned minus the $1.75 in Stripe fees.

**Signs.** Liabilities, such as a shop's balance, are positive. Assets, such as our money at Stripe, are negative.
A sale therefore starts with −50.00: Stripe holds $50.00 for us, and we owe the shop $48.05 of it.

## Accounts

| Owner | Account | Holds |
| --- | --- | --- |
| Customer | `available` | Spendable balance |
| | `held` | Balance reserved for a payment in progress |
| | `pot` | One savings pot |
| | `owed` | Debt after a bank reverses a top-up |
| Shop | `pending`, `available` | Sales revenue, first on hold and then available for payout |
| | `reserve` | Money held back for refunds and disputes |
| | `payout_in_transit` | Payouts on the way to the bank |
| | `prepaid` | Unspent gift cards and prepaid deals |
| Platform | `stripe_pending`, `stripe_available` | Our money at Stripe, before and after it settles |
| | `connect_balances` | Money in shops' Stripe accounts that has not reached their banks yet |
| | `fee_revenue`, `stripe_fees` | Our revenue and Stripe's fees |

Rewards, disputes and bank top-ups have their own accounts, not listed here.

## Signed log

Every journal is also added to a signed, append-only log. Customers and shops can verify on their own device that their entry is in the log
and that the log was never rewritten.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/sealed-dark.svg"><img src="../images/sealed-light.svg" width="100%" alt="The tamper-evident ledger log. Core commits a payment to the ledger; the payment path is unchanged. A changefeed tells a separate process, core-ledger-log, which hashes the journal and its postings and appends the result as the next leaf of a Merkle tree. Each batch ends in a signed checkpoint: the size and the root hash. The proof that a payment is in the tree is the list of sibling hashes up to the root: three for eight entries, twenty for a million. Three parties verify the log: the nightly check in Python recomputes every hash from the ledger, a customer's device stores the last checkpoint and checks that the log is append-only, and a public log can keep a copy."></picture>

The log does not prevent changes, but makes them detectable. Design, limits and sources: [0023](0023-the-books-are-sealed.md).

## Tables

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/tables-dark.svg"><img src="../images/tables-light.svg" width="100%" alt="Entity relationship diagram of the payment tables in CockroachDB. An order has funding plans and payment attempts. A payment and a refund each reference a journal. A journal has postings that sum to zero. Each posting belongs to a ledger account, which has one balance row and, for accounts without a minimum balance, 16 shards. Each wallet has a ledger account and each payout a journal. The outbox and idempotency rows are saved in the same transactions, and every journal is an entry in an append-only log."></picture>

- **Immutable entries.** The database rejects changes to journals and postings. Mistakes are corrected with a new
  journal that references the original.
- **Integer amounts.** All amounts are whole cents.
- **Stored balances.** Balances are updated in the same transaction as the postings. Accounts that every payment uses, such as our fees,
  are split over 16 rows so that payments do not wait for each other. `Ledger.balance` adds them up.
- **Itemised payouts.** A payout claims its postings, and each posting can be claimed only once, so every payout can list its sales.
- **Hourly reconciliation.** `recon` verifies the whole ledger and compares it with Stripe's records. Mismatches
  go to manual review ([runbook](../runbooks/stripe-reconciliation-exception.md)).

Code: [`packs/ledger`](../../ruby/core/packs/ledger). Lock order:
[core's README](../../ruby/core/README.md#concurrency-rules).
