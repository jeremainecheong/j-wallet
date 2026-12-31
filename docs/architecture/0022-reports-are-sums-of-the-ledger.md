# 0022. Reports are sums of the ledger, stored by the shop's day

Status: accepted (2026-12-29). Since [0031](0031-reports-from-clickhouse.md) most reports are read from ClickHouse, and the stored days answer when it cannot.

## Context

A shop runs on its figures: sales next to last week, tax for a return, a statement to hold against the bank's, entries for the
bookkeeper. They have to agree with each other and with the balance to the cent, and open at once for a shop with thousands of sales a day.

## Decision

Every figure is a sum over the ledger postings of the shop's own accounts (`ruby/core/packs/reports`). Orders, payments and refunds only
say what a posting was for. Sales less each cost is therefore always what the balance changed by, and money of an unknown kind shows up
under "other" instead of going missing.

A day is worked out once, after it ends on the shop's clock, and stored. Today is worked out when asked, by the same SQL. The stored rows
can be thrown away at any time.

Since December 2026 the hours of today that are over are stored too, for shops whose reports were read since yesterday, so only the last hour
is worked out when asked. When the day is over its hours are thrown away and the day is made whole.

The entries for Xero and QuickBooks come from the same rows. They leave out payouts, because the bank's own statement brings those in, and
keep what jwallet holds as an account of its own that payouts leave.

## Not chosen

- **Counters updated by each payment.** Every sale at a shop would write the same row, which slows down paying, and a missed update would
  stay wrong.
- **A stream into a reporting database.** Figures would trail behind the sale the owner is looking at, and it is one more thing to run.
- **Writing to Xero and QuickBooks directly.** That needs an approved app with each of them. Files work today, with any plan.

## Consequences

- Taking a payment never waits for a report.
- Changing a shop's time zone or a rule works out all its days again; raise `Rollup::VERSION` for the latter.
- `Reports.differences` proves the stored days against the ledger, the demo refuses to start if they
  differ, and the ledger integrity run (`jwallet_recon`) checks every shop again each hour.
