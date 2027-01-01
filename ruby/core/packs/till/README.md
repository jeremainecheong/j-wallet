# Till

Counter sales: items sold and daily totals. The items are the shop's products (`Catalog`).

- **A sale is paid only when its order is COMPLETED.** The till shows the order's status, so it never shows a payment that has not
  completed. The status is calculated when read (`Till::Sales.status`), not stored.
- **The order is created when the customer presses Pay**, tip included. Changing the tip voids the unpaid order and creates a new
  one under a lock on the sale, so only one order can be paid. Lock order: sale, then order.
- **Expiry: 15 minutes.** `orders.pay_before` holds the same limit, so the order itself refuses a late payment. A card charge
  already in progress completes.
- **Cancelling** voids the order. It is refused once the sale is paid or a card is being charged.
- **`confirmation`** is a four-digit code that the till has from the start and the customer sees only after paying. Staff use it
  to verify a payment while the till is offline. `ResolveTillSale` never returns it for an unpaid sale.
- **Prices** come from the catalog at the time of sale and are stored on the sale. If the till shows an outdated price, the sale
  is refused (`till_price_changed`) and nothing is charged. A sale is also refused when stock is insufficient (`till_sold_out`),
  but stock is reduced only when the customer pays.
- **Tax** is calculated by the tax pack at the shop's rates. `subtotal` is what the customer pays before a tip, tax included; the
  lines keep the shop's own prices, and `tax_added` says whether tax was added on top of them.
- **Tips** are off by default, and limited to the sale amount or $20. A sale is $0.50 to $10,000.
- **Rewards** come from the rewards pack: `Till::Sales.reward` is what a customer can use before an order exists, and it covers
  the items, never the tip. A paid sale shows the amount a reward covered and the reward it earned. The daily totals list amounts
  covered by rewards separately from money received.
- **Several tills** (`Till::Registers`, table `orders.till_registers`), each at one location. A device states which till it is; in
  a shop with one till that is the default. A sale records its till, and its order the location. Closing a location closes its
  tills.
- **Staff identification** (`Till::Place`): once a shop has staff (staff pack), a sale requires the token issued for a PIN and is
  refused without it (`till_staff_needed`). `taken_by` is still the account the device is signed in with. A retry with the same
  key returns the sale even if that person has since left the till.
- **Per-person totals** (`Till::People`): sales, hours and tips per person over up to 35 days. A sale keeps the shop's tip rule
  from the time it was made. A shared tip is split equally between everyone clocked in at that location when it was paid;
  remaining cents go to people chosen from the sale's id, so the parts always add up to the tip. A refund reduces the tip only by
  the amount beyond the items sold, and a lost dispute never does, because that is the shop's loss. These are amounts owed; no
  money is moved.
- **End of day** (`Till::Closings`, tables `orders.till_closings` and `till_closing_refunds`): closing a till fixes its totals. A
  sale belongs to a closing by reference (`till_sales.closing_id`), not by time range, so a payment that finishes while the till
  is being closed is counted exactly once, in this closing or the next. The same applies to refunds, which count once they
  succeed. Only the last 35 days are considered. A lost dispute is not part of the till's totals: it appears in payouts.
- Refunds are ordinary order refunds (`Payments`).

Permissions are in the accounts pack: a CASHIER has only `till.sell`. Items and tips need `payments.manage`. The day's totals,
closings and refunds of till sales are also open to a MANAGER (`location.run`).

**Staff restricted to some locations** (accounts pack, `Accounts::Reach`): every call that reads or changes something at a
location takes `within`, the permitted location ids, or nil for all. New calls must take it too. Tills at other locations are
hidden, sales and closings there are "not found", and totals include only permitted locations. Without a till at their location
they cannot sell (`till_not_here`).
