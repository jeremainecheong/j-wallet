# Life of a payment

How a card payment is processed, and how failures are handled.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/payment-dark.svg"><img src="../images/payment-light.svg" width="100%" alt="One card payment, in order. The browser sends Pay to edge_api. edge_api asks core to approve, which saves the order as APPROVED and the attempt as PENDING in CockroachDB in one transaction. edge_api starts a Temporal workflow named after the attempt. The orchestrator asks stripe_bridge to charge, and it creates a PaymentIntent at Stripe with the attempt ID as the idempotency key. The orchestrator applies the outcome in core, which writes the journal, the payment, the order as COMPLETED and an outbox event in one transaction. The customer sees Paid. A changefeed then publishes the event to Kafka, and from there it goes to the shop's server and the customer. Stripe's webhook reports the same result and has no further effect."></picture>

1. **Request.** The website sends the chosen payment method (card, balance or both) to `edge_api`.
2. **Approval.** `core` marks the order `APPROVED` and saves a payment attempt in one transaction. Every later step uses the
   attempt's ID.
3. **Workflow.** `edge_api` starts the workflow `card-payment-<attempt id>`. Two workflows with the same name cannot run
   at the same time, so pressing Pay twice does not charge twice.
4. **Charge request.** The orchestrator asks `stripe_bridge` to charge the card, and retries if the network fails.
5. **Stripe call.** `stripe_bridge` calls Stripe with the idempotency key `<attempt id>:create`. For a repeated key, Stripe returns its original response and does not charge again.
6. **Result.** `core` saves the ledger entry, the payment, the completed order and an event in one transaction.
7. **Confirmation.** The page shows "Paid". Stripe also sends a webhook, which can arrive earlier, later or more
   than once. The result is applied only the first time.
8. **Notifications.** The saved event triggers the webhook to the shop's server, the customer's receipt and any notifications.

A payment from the balance skips steps 3 to 5, because `core` completes it in one transaction. For a payment split between balance and
card, `core` first reserves the balance part and releases it if the card is declined.

## Payment states

| State | Meaning | Next |
| --- | --- | --- |
| `PENDING` | Saved, waiting for Stripe | Any other state |
| `REQUIRES_ACTION` | The bank requires the customer to confirm the payment (3-D Secure) | Cancelled after 24 hours |
| `AUTHORIZED` | The bank has reserved the money | Captured by the shop, or released after 6 days |
| `PROCESSING` | A bank payment is in progress | The bank confirms or rejects it within days |
| `CAPTURE_REQUESTED`, `CANCEL_REQUESTED` | The shop has captured or cancelled, and Stripe is being updated | `CAPTURED` or `CANCELED` |
| `UNKNOWN` | No response from Stripe | [Resolved automatically](#unknown-outcomes-from-stripe) |
| **`CAPTURED`** | Paid and recorded in the ledger | Final |
| **`DECLINED`**, **`CANCELED`**, **`FAILED`** | Not paid | Final. After a decline the order can be paid again |

## Unknown outcomes from Stripe

When Stripe does not respond, the money may or may not have moved. Charging again could take it twice, and giving up could lose a
successful payment. The payment is therefore marked `UNKNOWN` until Stripe confirms the outcome.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/unknown-dark.svg"><img src="../images/unknown-light.svg" width="100%" alt="Handling a Stripe timeout. For ten minutes the same request is retried with the same idempotency key. Then the attempt is UNKNOWN and the order cannot be paid a second time. Until 23 hours the key is replayed; after that Stripe is searched for our reference. If Stripe still has no record after 25 hours the attempt ends as FAILED and the customer is not charged. A webhook can resolve it at any time."></picture>

Refunds, payouts and disputes work the same way ([0010](0010-resumable-workflows-and-one-recovery-sweep.md)). [test/chaos](../../test/chaos/README.md) tests each of them by interrupting it at critical points.

## Webhooks and notifications

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/events-dark.svg"><img src="../images/events-light.svg" width="100%" alt="Core writes the business change and an outbox row in one transaction. Two CockroachDB changefeeds publish the rows to two Kafka topics, keyed so that one entity&#x27;s events stay in order. webhook_dispatcher writes one delivery for each endpoint, claims it with a 60 second lease and sends it signed, with up to 20 tries over about three days. mailer writes one row for each message and sends it through Resend, SMTP or Web Push."></picture>

A payment is final once `core` saves it, whatever happens to the messages about it. Messages can be delivered more than once,
so receivers should deduplicate by event ID.

- Webhook format and retries: [webhook_dispatcher](../../ruby/webhook_dispatcher/README.md)
- Emails and notifications: [mailer](../../ruby/mailer/README.md)
- Workflow inputs, signals and timings: [stripe_bridge](../../ruby/stripe_bridge/README.md)
