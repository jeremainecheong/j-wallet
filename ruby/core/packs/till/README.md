# Till

Sales at the counter: what was rung up, and one day's totals. The items are the shop's products (`Catalog`).

- **A sale is paid when its order is COMPLETED, and never for another reason.** The till shows what that says, so it cannot run ahead of
  the money. Status is worked out when read (`Till::Sales.status`), not stored.
- **The order is made when the customer presses Pay**, tip included. Another tip voids the unpaid order and makes a new one under a lock
  on the sale, so only one order can ever be paid. Locks go sale, then order.
- **15 minutes.** `orders.pay_before` holds the same limit, so a late Pay is refused by the order itself. A card already being charged finishes.
- **Cancelling** voids the order. It is refused once the sale is paid or a card is being charged.
- **`confirmation`** is four digits the till knows from the start and the customer sees only after paying. It is how staff check a payment
  while the till has no connection. `ResolveTillSale` never returns it for an unpaid sale.
- **Prices** come from the shop's list at the time of sale and are kept on the sale. When the till shows an older price the sale is refused
  (`till_price_changed`) and nothing is charged. A sale is refused when too few are left (`till_sold_out`), but stock only goes down
  when the customer pays.
- **Tax** is worked out by the tax pack at the shop's rates. `subtotal` is what the customer pays before a tip, tax included; the lines keep
  the shop's own prices, and `tax_added` says whether the tax came on top of them.
- **Tips** are off until the shop turns them on, at most the sale itself or $20. A sale is $0.50 to $10,000.
- **Rewards** come from the rewards pack: `Till::Sales.reward` is what a customer may use before there is an order, and it covers what
  was sold, never the tip. A paid sale says what a reward covered and what it earned. The day counts what customers paid as taken and what
  rewards covered on its own line, because no money came in for it.
- **Several tills** (`Till::Registers`, table `orders.till_registers`), each at one location. A device says which one it is; a shop with only
  one means that one. A sale keeps its till, and its order the location. A closed location closes its tills.
- **Who sells** (`Till::Place`): once a shop has staff (staff pack), a sale needs the token someone got for their PIN and is refused without
  it (`till_staff_needed`). `taken_by` stays the account the device is signed in with. A retry with the same key returns the sale even if
  that person has left the till since.
- **People** (`Till::People`): sold, hours and tips per person over up to 35 days. A sale keeps the shop's tip rule of the moment it was
  made. A shared tip is split equally, at the time it was paid, between everyone clocked in at that location; odd cents go to people the
  sale's id picks, so the parts always add up to the tip. A refund comes out of the tip only beyond what was sold, and a lost dispute never
  does: that is the shop's loss. This says who is owed what; it moves no money.
- **End of the day** (`Till::Closings`, tables `orders.till_closings` and `till_closing_refunds`): closing a till fixes its totals. A sale
  belongs to the closing that took it (`till_sales.closing_id`), not to a stretch of time, so a payment that finishes while the till is
  being closed is in this closing or the next, never both and never neither. The same goes for refunds, which count once they went
  through. Only the last 35 days are looked at. A lost dispute is not the till's: it shows in payouts.
- Refunds are ordinary ones on the order (`Payments`).

Who may do what is in the accounts pack: a CASHIER has `till.sell` alone. Items and tips need `payments.manage`. The day's totals,
closings and refunds of till sales are also open to a MANAGER (`location.run`).

**People kept to some locations** (accounts pack, `Accounts::Reach`): every call that reads or changes something at a location takes
`within`, the ids they may be at, nil for everywhere. A new one has to take it too. Tills elsewhere are not there for them, sales and
closings elsewhere are "not found", and totals add up only theirs. Without a till at their location they cannot sell (`till_not_here`).
