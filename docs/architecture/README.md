# Architecture

One service, `core`, makes every decision about money. The other services send it requests, report what happened, carry out its
decisions, or check its work.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/system-dark.svg"><img src="../images/system-light.svg" width="100%" alt="The architecture of jwallet. Customers, shops and staff reach the Next.js website through an HTTPS proxy; a shop&#x27;s own server calls the REST API. Both end at edge_api on Rails, which keeps rate limits and sessions in Redis and calls core over gRPC. Core, in Ruby, is the only service that moves money and writes to CockroachDB. Temporal runs the long work: the orchestrator reports to core, and stripe_bridge is the only service that calls Stripe. Changefeeds publish committed changes to Kafka, whose events have fixed shapes. From there webhook_dispatcher tells shops&#x27; servers, mailer tells people, a feed fills ClickHouse for the shops&#x27; reports, and Flink looks for fraud across payments. Another process seals every entry into a signed log, and Spark and Iceberg keep all of history in a data lake. Everything is watched with OpenTelemetry, Prometheus, Loki, Tempo, Pyroscope and Grafana. On Kubernetes, Istio encrypts what services say to each other, Vault gives out database logins that last an hour, KEDA adds workers when queues grow, and Argo Rollouts releases to a few customers first."></picture>

**Read next:** [Life of a payment](life-of-a-payment.md) · [How the books work](the-books.md) · [Speed and scale](performance.md) · [Staying right when things break](reliability.md) · [Where it runs](hosting.md) · [Security](security.md)

## The services

| Service | Owns | Never does |
| --- | --- | --- |
| [`core`](../../ruby/core/README.md) | Balances, journals, orders, payments, payouts, and the rules for all of them | Calls Stripe |
| [`edge_api`](../../ruby/edge_api/README.md) | Signing in, API keys, rate limits, the REST and GraphQL APIs | Keeps money state |
| [`orchestrator`](../../ruby/orchestrator/README.md) | Work that takes seconds or days: payments, refunds, payouts, disputes, and the schedules | Decides an outcome. Core does |
| [`stripe_bridge`](../../ruby/stripe_bridge/README.md) | Every call to Stripe, and every webhook from it | Runs with live keys |
| [`webhook_dispatcher`](../../ruby/webhook_dispatcher/README.md) | Telling shops' servers what happened | Changes what happened |
| [`mailer`](../../ruby/mailer/README.md) | Emails and notifications | Sends the same one twice for one key |
| [`recon`](../../python/packages/jwallet_recon/README.md) | Checking the books against themselves and against Stripe | Writes to the ledger |
| `monitor` | Watching the money for alerts | Writes anything |
| [`web`](../../web/README.md) | Every screen | Gives a session token to a page's scripts |

Inside `core`, each folder in [`packs`](../../ruby/core/packs) is one subject, such as `ledger`, `payments` or `rewards`.
A pack can use only what another one makes public, and a check refuses anything else.

**What it is built with:**

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/stack-dark.svg"><img src="../images/stack-light.svg" width="100%" alt="What jwallet is built with, grouped into the website, services, data and events, analysis, watching it, running it, what is added on Kubernetes, and connections to others."></picture>

## What it guarantees

| Guarantee | How | Where |
| --- | --- | --- |
| **A request takes effect once** | Its key is saved in the same transaction as its effect. A refusal is final too, so a late copy cannot go through after the person was told no | `integration.idempotency_requests` |
| **Money is not spent twice** | Balances are locked in a fixed order and checked again inside the transaction, which runs again if it collides with another | `ledger.balances` |
| **The books balance** | Every journal adds up to zero when it is saved. Saved lines cannot be changed or deleted, and an hourly job adds everything up again | `ledger.journals`, `ledger.postings` |
| **A saved change is always announced** | The announcement is a row saved with the change, then published by the database ([0002](0002-outbox-via-changefeeds.md)) | `integration.outbox` |
| **Stripe is asked once** | Our id is saved before Stripe is called, and Stripe's idempotency key is made from it | `payments.payment_attempts` |
| **Nobody guesses** | No answer means `UNKNOWN` until Stripe says what happened | [Life of a payment](life-of-a-payment.md#when-stripe-does-not-answer) |
| **Nothing stays stuck** | Every money workflow can start again from the beginning and carry on. A sweep restarts lost ones every 5 minutes ([0010](0010-resumable-workflows-and-one-recovery-sweep.md)) | `RecoverySweepWorkflow` |
| **No Stripe event is missed** | Events are stored once by id and applied until they stick. Every 15 minutes, Stripe's own list is compared with ours | `integration.stripe_events` |
| **An email is sent once** | One row for each key, saved with the change it is about. After an unknown outcome it is sent again only while the provider still knows the key | `integration.emails` |

## Decisions

Each is one page: the problem, what was decided, and what it costs.

**Foundations**

| | |
| --- | --- |
| [0001](0001-ruby-core-python-edges.md) | Ruby for the core and everything that moves money, free-threaded Python for reading and computing |
| [0002](0002-outbox-via-changefeeds.md) | Changes are published to Kafka by the database itself |
| [0003](0003-python-is-read-only-for-money.md) | Python cannot move money, and must keep the GIL off |
| [0004](0004-ruby-to-python-job-handoff.md) | Ruby hands jobs to Python through a table |
| [0005](0005-temporal-own-postgres.md) | Temporal keeps its own Postgres |
| [0007](0007-sequel-for-ruby-data-access.md) | Sequel for data access, with whole transactions retried |
| [0026](0026-events-have-fixed-shapes.md) | Events have fixed shapes, and a change that would break a reader is refused |
| [0009](0009-self-hosted-observability.md) | Monitoring is self-hosted, and money is watched from the database |
| [0027](0027-features-have-switches.md) | Features have switches: for one shop first, and off within half a second |
| [0033](0033-who-may-do-what-is-in-one-place.md) | Who may do what is written in one place |
| [0034](0034-we-can-see-which-code-is-busy.md) | We can see which code is busy, all the time |
| [0010](0010-resumable-workflows-and-one-recovery-sweep.md) | Every money workflow resumes, and one sweep restarts the lost ones |
| [0030](0030-services-prove-who-they-are.md) | Services prove who they are, and what they say to each other is encrypted |
| [0036](0036-workers-follow-their-queues.md) | Workers follow their queues: more when much waits, fewer when it is quiet |
| [0039](0039-database-logins-that-expire.md) | Database logins last an hour, and belong to one process |

**Money in and out**

| | |
| --- | --- |
| [0006](0006-stripe-connect-funds-flow.md) | Stripe Connect with separate charges and transfers, and payouts on our schedule |
| [0008](0008-stripe-billing-for-plans.md) | Stripe Billing charges for plans, jwallet decides what a plan means |
| [0011](0011-bank-top-ups.md) | Part of a bank top-up is usable before it arrives, and a returned one is owed |
| [0016](0016-fraud-checks.md) | Every payment is checked for fraud first, and people decide the doubtful ones |
| [0022](0022-reports-are-sums-of-the-ledger.md) | Reports are sums of the ledger, stored by the shop's day |
| [0023](0023-the-books-are-sealed.md) | The books are sealed, so a change to the past shows |
| [0024](0024-payments-that-arrive-together-share-a-transaction.md) | Payments that arrive together share a transaction |
| [0025](0025-a-shop-can-change-databases-while-it-sells.md) | A shop can change databases while it sells |
| [0028](0028-fraud-across-payments.md) | Fraud that no single payment shows is found in a stream of all of them |
| [0029](0029-a-ledger-engine-of-our-own.md) | A ledger engine of our own, beside the ledger |
| [0031](0031-a-new-version-must-give-the-same-answers.md) | A new version must give the same answers before it takes over |
| [0032](0032-reports-from-clickhouse.md) | Reports come from ClickHouse, exact to the second |
| [0035](0035-losing-a-region-loses-nothing.md) | A payment is in two regions before anybody hears "paid", so losing one loses nothing |
| [0037](0037-cells.md) | jwallet can be split into cells, and shops leave a busy one by themselves |
| [0038](0038-new-versions-prove-themselves.md) | A new version proves itself on a few customers first |
| [0040](0040-a-lake-for-all-of-history.md) | All of history in a lake that Spark can ask |

**For shops and their customers**

| | |
| --- | --- |
| [0012](0012-rewards-are-ledger-money.md) | Rewards are money the shop has set aside, not points |
| [0013](0013-customers-are-asked.md) | A shop sees who a customer is, and writes to them, once they agree |
| [0014](0014-subscriptions-are-ordinary-orders.md) | A subscription is a calendar that makes ordinary orders |
| [0015](0015-savings-pots.md) | A savings pot is an account of its own, not a note on the balance |
| [0017](0017-prepaid-money-is-owed.md) | Prepaid money is owed until it is spent |
| [0018](0018-prepaid-deals.md) | A deal is an order that sells money to spend at one shop |
| [0019](0019-a-gift-card-is-its-code.md) | A gift card belongs to whoever has its code, until somebody saves it |
| [0020](0020-discount-codes-change-the-price.md) | A discount code changes the price, not the money |
| [0021](0021-planned-payments.md) | A planned payment pays each date once, and is never late |
