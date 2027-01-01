# Reports

Sales reports for a shop, in the shop's time zone.

- **The ledger is the only source.** Every figure is a sum over postings to the shop's accounts. `net` is the change in its
  balance, and `net = gross + fee + reward + prepaid` on every row, so the figures always match the balance to the cent.
- **Finished days are stored, today is not.** `Rollup` calculates a day once, fifteen minutes after it ends in the shop's time
  zone, into `reports.hours`, `items` and `accounts`. `Span` joins those rows with the same SQL run live for the rest. Both use
  the same definitions (`Sums`), so a stored day and a live one cannot differ.
- **Reports never delay payments.** Taking a payment never writes here. The orchestrator's `reports` schedule calls `BuildReports`
  every 15 minutes. If a shop is not up to date, its first reader triggers the update, or after 2 seconds gets figures calculated
  for that request alone.
- **Stored rows can always be rebuilt.** Changing the shop's time zone, or `Rollup::VERSION`, recalculates all of its days. Raise
  the version whenever a calculation changes.
- **`Reports.differences` compares the stored days with the ledger**, account by account.

## ClickHouse

With `CLICKHOUSE_URL`, reports are answered from a copy of the ledger in ClickHouse, a column-oriented analytics database
([decision 0032](../../../../docs/architecture/0032-reports-from-clickhouse.md)). Without it, or whenever it is unavailable or out
of date, the stored days above are used. Both give the same figures: every example in `reports_spec.rb` queries both and compares.

| In `Reports::Analytics` | |
| --- | --- |
| `Feed` | Receives committed journals from Kafka, reads their postings from the ledger, writes them to ClickHouse, and then records its position |
| `Loader` | Backfills a shop's history from before the feed began |
| `Audit` | Compares each shop's rows with the ledger's balances at one point in time, and reloads any shop that differs |
| `Snapshot` | Answers current queries: ClickHouse up to a point in time, and the ledger for the seconds after it |

`bin/reports-feed` runs the first three. When `Sums`, `Rows` or a table in `Store` changes what a row means, raise
`Analytics::VERSION`: the new version fills new tables, and each version of core reads only its own.

Definitions:

| Figure | Definition |
| --- | --- |
| Sales | The total of orders when they were paid, with tax and tips. Includes amounts paid with a reward or gift card. |
| Refunds | Counted on the day of the refund, not of the sale. A failed refund is subtracted again. |
| Rewards | Counted when spent, not when earned. |
| Fees | Payment fees. An instant payout's fee is counted with payouts. |
| Disputes | Money lost in disputes, and dispute fees. Money that is only held is not counted. |
| Items | Items sold, before refunds, because a refund is for an amount and not an item. |
| Tax | At the rates on the order's lines. A refund returns its share, and a full refund returns all of it. |

Other reports from the same rows:

- **`Reports.statement`**: the balance jwallet held for the shop before and after a period. Opening + `kept` - payouts = closing, or
  it raises an error.
- **`Reports.journal`**: the days as double entries for Xero or QuickBooks, each summing to zero, or it raises an error. The
  balance jwallet holds is a separate account (BALANCE). Payouts are not included: they come from the bank's statement, as a
  transfer from BALANCE. GIFT_CARDS matches the shop's prepaid account in the ledger, and the bonus of a prepaid deal is a cost on
  the day it is sold.
- **`Reports::Books`**: the mapping of each of those to the shop's own accounts. `web/lib/reports/books.ts` writes the files.

- **`Reports::Emails`**: the figures of a finished day, week or month for each subscriber, at 7:00 in the shop's time zone. The
  orchestrator's schedule asks core to send the emails that are due. Each is queued in the transaction that plans the next, so
  none is sent twice. Subscribers who left the team or lost permission to see the figures are removed.

A new kind of journal that changes a shop's balance is shown under "other" until `Sums::EVENTS` includes it. It is never omitted.
