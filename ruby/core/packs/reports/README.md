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

A new kind of journal that changes what a shop has shows up under "other" until `Sums::EVENTS` knows it. It is never lost.
