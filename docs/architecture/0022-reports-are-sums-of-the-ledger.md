# 0022. Reports as daily sums of the ledger

Status: accepted (2026-12-29). Since [0032](0032-reports-from-clickhouse.md) most reports are read from ClickHouse, and the stored days answer when it cannot.

## Context

Shops need figures: sales compared with last week, tax for a return, a statement to check against the bank's, entries for the
bookkeeper. They have to agree with each other and with the balance to the cent, and load quickly for a shop with thousands of
sales a day.

## Decision

Every figure is a sum over the ledger postings of the shop's own accounts (`ruby/core/packs/reports`). Orders, payments and
refunds only say what a posting was for. Sales minus costs therefore always equals the change in the balance, and entries of an
unknown kind appear under "other" instead of being omitted.

Each day is computed once, after it ends in the shop's time zone, and stored. The current day is computed on request, by the same
SQL. The stored rows can be deleted and rebuilt at any time.

Since December 2026 the completed hours of the current day are stored too, for shops whose reports were read since yesterday, so
only the last hour is computed on request. When the day ends, its hourly rows are replaced by one daily total.

The entries for Xero and QuickBooks come from the same rows. They leave out payouts, because the bank's own statement brings those
in, and treat the balance held by jwallet as a separate account from which payouts are made.

## Not chosen

- **Counters updated by each payment.** Every sale at a shop would write the same row, which slows down paying, and a missed update would
  stay wrong.
- **A stream into a reporting database.** Figures would lag behind the sale the owner is looking at, and it is one more system to
  run.
- **Writing to Xero and QuickBooks directly.** That needs an approved app with each of them. Files work today, with any plan.

## Consequences

- Taking a payment never waits for a report.
- Changing a shop's time zone or a rule recomputes all its days; raise `Rollup::VERSION` for the latter.
- `Reports.differences` checks the stored days against the ledger, the demo refuses to start if they differ, and the ledger
  integrity run (`jwallet_recon`) checks every shop again each hour.
