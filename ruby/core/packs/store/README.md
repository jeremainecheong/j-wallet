# Store

A shop's online store: customers order from `/s/<slug>`, pay, follow the order at `/o/<code>` and pick it up.

- **What it sells** are the shop's products with `online` set (`Catalog`). Prices, choices, tax and stock work as at the till, and
  both take from the same count.
- **A store order is paid when its order is COMPLETED**, and only then does the shop see it. `Pickups.state` works that out when read.
  `stage` is only how far the shop is with it. Staff can step back after a slip of the finger.
- **Pickup times** (`Calendar`) are worked out on the shop's own clock, so they are right on the days the clocks change. They sit on a
  grid that starts at midnight. A store may limit how many orders it promises within one slot; an unpaid order keeps its place for the
  15 minutes it has to be paid in. Two customers cannot both get the last place, because transactions are serializable.
- **As soon as possible** counts from when it was paid, not from when the page was opened.
- **Cancelling** refunds what was not refunded yet, then takes the order off the queue and puts its stock back. Money first: if it
  breaks in between, the customer has their money and trying again finishes the job. Customers may cancel until the shop starts.
- **A refund without cancelling**, a dispute, a reward or a payout is the order's own business and works like any other sale's. The
  queue shows what was refunded.
- **Events**: `store_order.ready` once, and `store_order.cancelled` when the shop cancels. The mailer turns them into an email and
  a notification.
