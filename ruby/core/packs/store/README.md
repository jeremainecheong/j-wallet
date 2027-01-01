# Store

A shop's online store: customers order from `/s/<slug>`, pay, track the order at `/o/<code>` and pick it up.

- **Products**: the shop's products with `online` set (`Catalog`). Prices, choices, tax and stock work as at the till, and both
  share the same stock count.
- **A store order is paid when its order is COMPLETED**, and only then does the shop see it. `Pickups.state` calculates this when
  read. `stage` records only the shop's preparation progress. Staff can move it back to correct a mistake.
- **Pickup times** (`Calendar`) are calculated in the shop's time zone, so they stay correct when daylight saving changes. Slots
  start at midnight. A store can limit the number of orders per slot; an unpaid order reserves its place for the 15 minutes
  allowed for payment. Two customers cannot both get the last place, because transactions are serializable.
- **As soon as possible** is measured from the time of payment, not from when the page was opened.
- **Cancelling** refunds the remaining amount, then removes the order from the queue and restores its stock. The refund comes
  first: if the process fails in between, the customer has the money and a retry completes the rest. Customers can cancel until
  the shop starts preparing the order.
- **A refund without cancelling**, a dispute, a reward or a payout works as for any other sale. The queue shows the refunded
  amount.
- **Events**: `store_order.ready` once, and `store_order.cancelled` when the shop cancels. The mailer turns them into an email and
  a notification.
