# Invoices

What a shop bills its own customers, and quotes that turn into invoices. The plan bills jwallet sends shops are in the billing pack.

- **One table, two kinds.** A quote and an invoice are the same document (`orders.invoices.kind`). Accepting a quote makes an invoice that
  is already sent and points back with `quote_id`.
- **Written, then frozen.** A draft can be changed or thrown away and has no number. Sending gives it the shop's next number, with no gaps,
  and from then on only the due date and reminders change. To correct one that was sent, cancel it and send a copy; it keeps its number.
- **Every payment online is an ordinary order** with `orders.orders.invoice_id`, so checkout, fees, refunds, disputes, rewards and payouts
  need nothing of their own. `InvoiceBalance` (orders pack) adds it up in the transaction that completes the order.
- **One order at a time can be paid.** Choosing another amount voids the unpaid one under a lock on the invoice, and while a payment is
  going through nobody can start a second. That is why an invoice cannot be overpaid. Locks go order, then invoice.
- **What may be paid**: all that is left, what is due now (the rest of the deposit), or any part when the shop allows parts. A part and
  what it leaves are both at least $0.50, the least a card can be charged.
- **Refunds and disputes** are shown beside the balance and never reopen it: a shop that gives money back has not billed it again. They
  do stop reminders.
- **Status is worked out when read** (`Invoices::View`), overdue included, against today where the shop is.
- **Reminders** go out 3 days before the due date, on it, and 3, 7 and 14 days after, at 9:00 where the shop is
  (`InvoiceReminders` in the orchestrator). A shop can send one itself once in 24 hours.
- **200 sent a day per shop**, since anyone with an account could otherwise have us email strangers.
- **Tax** comes from `Tax.quote` and is stored on the invoice. A part payment's order carries its share of the lines, so tax reports count
  what was collected (`Invoices::Shares`).
