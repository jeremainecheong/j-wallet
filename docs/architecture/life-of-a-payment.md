# Life of a payment

A customer presses Pay. This page follows the payment until the screen says "Paid", and then explains what happens when something goes
wrong along the way.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/payment-dark.svg"><img src="../images/payment-light.svg" width="100%" alt="One card payment, in order. The browser sends Pay to edge_api. edge_api asks core to approve, which saves the order as APPROVED and the attempt as PENDING in CockroachDB in one transaction. edge_api starts a Temporal workflow named after the attempt. The orchestrator asks stripe_bridge to charge, and it creates a PaymentIntent at Stripe with the attempt id as the key. The orchestrator applies the answer in core, which writes the journal, the payment, the order as COMPLETED and an outbox event in one transaction. The customer sees Paid. A changefeed then takes the event to Kafka, and from there to the shop&#x27;s server and the customer. Stripe&#x27;s webhook says the same again, and nothing changes."></picture>

1. **The customer pays.** The website sends the choice of card, balance or both to `edge_api`.
2. **Core approves.** One transaction marks the order `APPROVED` and saves a payment attempt. From here on, every service uses the
   attempt's id to refer to this payment.
3. **The work starts.** `edge_api` starts a workflow called `card-payment-<attempt id>`. Two workflows with the same name cannot run
   at the same time, so pressing Pay twice does not charge twice.
4. **The orchestrator asks `stripe_bridge` to charge the card,** and asks again if the network fails.
5. **`stripe_bridge` calls Stripe** with the key `<attempt id>:create`. If the same key is sent again, Stripe returns its first answer and does not charge again.
6. **Core applies the result.** One transaction saves the ledger entry, the payment, the completed order and an event about it.
7. **The page says "Paid".** Stripe also sends a webhook about the same payment. It can arrive earlier or later, and more
   than once, but the result is only applied the first time.
8. **Everyone else is told.** The saved event triggers the webhook to the shop's server, the customer's receipt and any notifications.

Paying from a balance skips steps 3 to 5, because core can do everything in one transaction. When a payment is split between balance and
card, core first sets aside the part from the balance, and gives it back if the card is declined.

## The states of a payment

| State | Meaning | What comes next |
| --- | --- | --- |
| `PENDING` | Saved, but Stripe has not answered yet | Any of the other states |
| `REQUIRES_ACTION` | The bank wants the customer to confirm the payment (3-D Secure) | Cancelled after 24 hours |
| `AUTHORIZED` | The bank has set the money aside for the shop | The shop takes the money, or it is released after 6 days |
| `PROCESSING` | A bank payment is on its way | The bank answers after some days |
| `CAPTURE_REQUESTED`, `CANCEL_REQUESTED` | The shop has decided, and Stripe is being informed | `CAPTURED` or `CANCELED` |
| `UNKNOWN` | Stripe did not answer | See below |
| **`CAPTURED`** | Paid, and in the books | Finished |
| **`DECLINED`**, **`CANCELED`**, **`FAILED`** | Not paid | Finished. After a decline the order can be paid again |

## When Stripe does not answer

This is the hard case, because nobody knows whether the money has moved. Charging again could take it twice, and giving up could lose a
payment that went through. So the payment is marked `UNKNOWN` until Stripe can say what happened.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/unknown-dark.svg"><img src="../images/unknown-light.svg" width="100%" alt="A timeline. For ten minutes the request is repeated with the same key. Then the attempt is UNKNOWN: until 23 hours it is asked again, then searched for at Stripe, and after 25 hours without a trace it fails and nobody is charged."></picture>

The rules come from [decision 0010](0010-resumable-workflows-and-one-recovery-sweep.md). The same approach covers refunds, payouts
and disputes, and [test/chaos](../../test/chaos/README.md) tests it by stopping each of them at the worst possible moment.

## Telling everyone else

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/events-dark.svg"><img src="../images/events-light.svg" width="100%" alt="Core writes the business change and an outbox row in one transaction. Two CockroachDB changefeeds publish the rows to two Kafka topics, keyed so that one entity&#x27;s events stay in order. webhook_dispatcher writes one delivery for each endpoint, claims it with a 60 second lease and sends it signed, with up to 20 tries over about three days. mailer writes one row for each message and sends it through Resend, SMTP or Web Push."></picture>

The payment is final when core saves it. If a message about it fails or is sent again, the payment itself does not change. A message can
arrive twice, so a receiver should remember the event ids it has already handled.

- What a webhook looks like, and how it is retried: [webhook_dispatcher](../../ruby/webhook_dispatcher/README.md)
- Emails and notifications: [mailer](../../ruby/mailer/README.md)
- The workflow's exact inputs, signals and timings: [stripe_bridge](../../ruby/stripe_bridge/README.md)
