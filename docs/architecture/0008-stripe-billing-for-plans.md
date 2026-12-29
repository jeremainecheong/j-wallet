# 0008. Stripe Billing charges for plans, J-Wallet decides what a plan means

Status: accepted (2026-12-29)

## Decision

- One organisation is one billing customer, covering its test and live merchants. A merchant without an
  organisation is its own customer.
- Stripe Billing owns the subscription, its renewals, retries and invoices. J-Wallet owns the plans
  (`ruby/core/packs/billing/config/plans.yml`), the fees a plan gives, usage and limits.
- A plan changes in J-Wallet only from what Stripe reports: an event, or the hourly sweep, reads the
  subscription again and core applies the snapshot. Older snapshots are ignored.
- The fees in force are stored on the merchant, so taking a payment never reads billing. Rates agreed
  with one merchant stay when its plan changes.
- Usage is counted from payments, not metered as it happens: a period is counted once, when it closes, and
  its overage goes on that customer's next invoice.
- What merchants pay J-Wallet is revenue in the ledger, from the platform's own Stripe balance. It is
  reconciled like any other charge.
- Billing never blocks a payment. A plan limits how many keys, webhooks and team members can be added;
  what exists already keeps working after a downgrade.

## Consequences

- Plans are versioned: changing a price adds a version, and existing customers keep theirs until they move.
- An unpaid plan ends in Stripe after its last retry, and the customer falls back to the free plan's rates.
- No sales tax yet, and refunding an invoice is done in Stripe without a ledger entry.
