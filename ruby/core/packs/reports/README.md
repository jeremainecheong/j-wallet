# Reports

What a shop's sales came to, by the shop's own clock.

- **The ledger is the only source.** Every figure is a sum over postings to the shop's accounts. `net` is what its balance changed by,
  and `net = gross + fee + reward + prepaid` on every row, so sales less every cost is always what the shop keeps, to the cent.
- **Finished days are stored, today is not.** `Rollup` works a day out once, fifteen minutes after it ends at the shop, into
  `reports.hours`, `items` and `accounts`. `Span` joins those rows with the same SQL run live for the rest. There is one set of sums
  (`Sums`), so a stored day and a live one cannot disagree.
- **Nothing waits for a report.** Taking a payment never writes here. The orchestrator's `reports` schedule calls `BuildReports` every
  15 minutes; a shop it has not reached is brought up to date by its first reader, or worked out for that reader alone after 2 seconds.
- **Stored rows can always be thrown away.** Changing the shop's time zone, or `Rollup::VERSION`, works all of its days out again.
  Raise the version whenever a sum changes.
- **`Reports.differences` compares the stored days with the ledger**, account by account.

## ClickHouse

With `CLICKHOUSE_URL`, reports are answered from a copy of the ledger in ClickHouse, a database made for adding up many rows
([decision 0031](../../../../docs/architecture/0031-reports-from-clickhouse.md)). Without it, or whenever it cannot be relied on, the stored days
above answer. Both give the same figures: every example in `reports_spec.rb` asks both and compares.

| In `Reports::Analytics` | |
| --- | --- |
| `Feed` | Hears from Kafka which journals were committed, reads what they did from the ledger, writes that to ClickHouse, and then notes how far it got |
| `Loader` | Brings in what a shop did before the feed began |
| `Audit` | Holds each shop's rows against the ledger's balances at one moment, and has a shop that differs loaded again |
| `Snapshot` | Answers for a shop as of now: ClickHouse up to a moment, the ledger for the seconds after it |

`bin/reports-feed` runs the first three. When `Sums`, `Rows` or a table in `Store` changes what a row means, raise `Analytics::VERSION`: the new
version fills new tables, and core of either version only reads its own.

What a figure counts:

| Figure | Counts |
| --- | --- |
| Sales | What orders came to when they were paid, with tax and tips. A reward or gift card is part of it. |
| Refunds | When they were made, whatever day the sale was. One that did not arrive comes back off. |
| Rewards | When they are spent, not when they are earned. |
| Fees | The fees of payments. An instant payout's fee is with payouts. |
| Disputes | Money taken back for lost disputes, and dispute fees. Money only held is not gone. |
| Items | What was sold, before refunds: a refund is of an amount, not of an item. |
| Tax | By the rates on the order's lines; a refund gives back its share, and refunding all of an order gives back all of it. |

Besides sales, the same rows give:

- **`Reports.statement`**: what jwallet held for the shop before some days and after them. Opening + kept - payouts = closing, or it raises.
- **`Reports.journal`**: the days as double entries for Xero or QuickBooks, each adding up to zero, or it raises. What jwallet holds is an
  account of its own (BALANCE), and payouts are left out: the bank's statement brings them, as a transfer from BALANCE. GIFT_CARDS moves
  exactly as the shop's prepaid account in the ledger does, and what a deal gives on top is a cost on the day it is sold.
- **`Reports::Books`**: which of the shop's own accounts each of those goes to. `web/lib/reports/books.ts` writes the files.

- **`Reports::Emails`**: the figures of a finished day, week or month for each person who asked, at seven in the morning at the shop. The
  orchestrator's schedule asks core to send what is due; the email is queued in the transaction that plans the next, so none is sent twice.
  Someone who left the team, or may no longer see the figures, is dropped.

A new kind of journal that changes what a shop has shows up under "other" until `Sums::EVENTS` knows it. It is never lost.
