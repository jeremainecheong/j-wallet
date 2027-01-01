# Invoices

Invoices a shop sends to its own customers, and quotes that turn into invoices. Invoices from jwallet to shops are in the billing
pack.

- **Quotes and invoices share one table** (`orders.invoices.kind`). Accepting a quote creates an invoice that is already sent and
  refers to it with `quote_id`.
- **Sent invoices are immutable.** A draft can be changed or deleted and has no number. Sending assigns the shop's next number,
  with no gaps, and after that only the due date and reminders can change. To correct a sent invoice, cancel it and send a copy;
  the cancelled one keeps its number.
- **Every online payment is an ordinary order** with `orders.orders.invoice_id`, so checkout, fees, refunds, disputes, rewards and
  payouts need no special handling. `InvoiceBalance` (orders pack) updates the balance in the transaction that completes the
  order.
- **Only one order can be paid at a time.** Choosing another amount voids the unpaid order under a lock on the invoice, and a
  second payment cannot start while one is in progress. An invoice therefore cannot be overpaid. Lock order: order, then invoice.
- **Payable amounts**: the full balance, the amount due now (the rest of the deposit), or any part if the shop allows partial
  payments. A part payment and the remaining balance must each be at least $0.50, the minimum card charge.
- **Refunds and disputes** are shown beside the balance and never reopen it, because a refund does not bill the customer again.
  They do stop reminders.
- **Status is calculated when read** (`Invoices::View`), including overdue, using the current date in the shop's time zone.
- **Reminders** go out 3 days before the due date, on it, and 3, 7 and 14 days after, at 9:00 in the shop's time zone
  (`InvoiceReminders` in the orchestrator). A shop can send one manually once every 24 hours.
- **A shop can send 200 a day**, to prevent the use of jwallet for spam.
- **Tax** comes from `Tax.quote` and is stored on the invoice. A part payment's order carries its share of the lines, so tax reports count
  what was collected (`Invoices::Shares`).
