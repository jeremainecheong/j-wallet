# Life of a payment

A customer presses Pay. This is what happens before the page says "Paid", and what happens when something goes wrong on
the way.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/payment-dark.svg"><img src="../images/payment-light.svg" width="100%" alt="One card payment in eight steps, from the customer through edge_api, core, the orchestrator and stripe_bridge to Stripe and back. Core saves the approval in one transaction, and the result in another."></picture>

1. **The customer pays.** The website sends the choice of card, balance or both to `edge_api`.
2. **Core approves.** One transaction marks the order `APPROVED` and saves a payment attempt. From here on, the attempt's
   id names this payment everywhere.
3. **The work starts.** `edge_api` starts a workflow called `card-payment-<attempt id>`. Two with that name cannot run
   at once, so pressing twice changes nothing.
4. **The orchestrator asks for the charge,** and asks again if the network fails.
5. **`stripe_bridge` calls Stripe** with the key `<attempt id>:create`. Stripe answers a repeated key with its first answer.
6. **Core applies the result.** One transaction saves the journal, the payment, the finished order and the event.
7. **The page says "Paid".** Stripe's webhook about the same payment arrives before or after, once or more, and changes
   nothing the second time.
8. **Everybody else hears.** The shop's server, the customer's receipt and any notifications come from the saved event.

Paying from a balance is shorter: steps 3 to 5 fall away, and core does it all in one transaction. A split payment sets the
balance's part aside first, and gives it back if the card is declined.

## Where a payment can stand

| State | Meaning | What comes next |
| --- | --- | --- |
| `PENDING` | Saved, and Stripe has not answered yet | Any of the others |
| `REQUIRES_ACTION` | The bank wants to see the customer (3-D Secure) | Cancelled after 24 hours |
| `AUTHORIZED` | The bank has set the money aside for the shop | The shop takes it, or it is let go after 6 days |
| `PROCESSING` | A bank payment on its way | The bank answers in days |
| `CAPTURE_REQUESTED`, `CANCEL_REQUESTED` | The shop has decided, and Stripe is being told | `CAPTURED` or `CANCELED` |
| `UNKNOWN` | Stripe did not answer | See below |
| **`CAPTURED`** | Paid, and in the books | Finished |
| **`DECLINED`**, **`CANCELED`**, **`FAILED`** | Not paid | Finished. After a decline the order can be paid again |

## When Stripe does not answer

This is the hard case. The money may have moved, or it may not. Charging again could take it twice, and giving up could lose a
payment that went through.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/unknown-dark.svg"><img src="../images/unknown-light.svg" width="100%" alt="A timeline. For ten minutes the request is repeated with the same key. Then the attempt is UNKNOWN: until 23 hours it is asked again, then searched for at Stripe, and after 25 hours without a trace it fails and nobody is charged."></picture>

The rules come from [decision 0010](0010-resumable-workflows-and-one-recovery-sweep.md). The same approach covers refunds, payouts
and disputes, and [test/chaos](../../test/chaos/README.md) stops each of them at its worst moment to prove it.

## Telling everybody else

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/events-dark.svg"><img src="../images/events-light.svg" width="100%" alt="Core saves the change and an outbox row in one transaction. The database publishes the row to Kafka. webhook_dispatcher sends signed webhooks to the shop, and mailer sends emails and notifications."></picture>

The payment is final when core saves it. Messages about it can fail, repeat or be sent again without changing it. They can
also arrive twice, so a receiver should remember the event ids it has handled.

- What a webhook looks like, and how it is retried: [webhook_dispatcher](../../ruby/webhook_dispatcher/README.md)
- Emails and notifications: [mailer](../../ruby/mailer/README.md)
- The workflow's exact inputs, signals and timings: [stripe_bridge](../../ruby/stripe_bridge/README.md)
