# Service targets

| Target | Promise, over 30 days | Budget |
| --- | --- | --- |
| `api` | 99.9% of API requests do not fail on our side | 43 minutes of full outage |
| `payments` | 99% of approved payments are answered within one second | 1 in 100 |
| `stripe` | 99.5% of the time, every Stripe event is applied within a minute | 3.6 hours |
| `webhooks` | 99% of the time, no merchant webhook is over a minute late | 7.2 hours |

Being refused (no money, wrong input, not signed in) is a correct answer and does not count. When a budget is used
up, reliability work goes before features until it recovers.

What we have measured so far, and what is still only a promise: [scorecard](../scorecard.md).

## BudgetBurningFast

**Means.** At this pace the month's budget is gone within days. Customers notice now.

**Do.** Open **Services**. For `api`, the Routes table shows which route fails and Errors shows why. For `payments`, open a slow trace (Explore, Tempo,
`{ name = "POST /graphql approveOrder" && duration > 1s }`) and read which step took the time. For `stripe` and `webhooks`, see
[StripeEventsNotApplied](stripe-events.md#stripeeventsnotapplied) and [WebhookBacklog](webhooks-and-emails.md#webhookbacklog).
Began with a release: roll back first.

## BudgetBurningSlowly

**Means.** Nothing is on fire, but the month will end over budget.

**Do.** This working week, find the largest cause over three days in the same places and fix it.
