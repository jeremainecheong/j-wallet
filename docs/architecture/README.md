# Architecture

All money logic lives in one service, `core`. The other services send it requests, carry out its decisions or check its results.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/system-dark.svg"><img src="../images/system-light.svg" width="100%" alt="The architecture of jwallet. Customers, shops and staff reach the Next.js website through an HTTPS proxy; a shop&#x27;s own server calls the REST API. Both end at edge_api on Rails, which keeps rate limits and sessions in Redis and calls core over gRPC. Core, in Ruby, is the only service that moves money and writes to CockroachDB. Temporal runs the long work: the orchestrator reports to core, and stripe_bridge is the only service that calls Stripe. Changefeeds publish committed changes to Kafka, whose events have fixed shapes. From there webhook_dispatcher tells shops&#x27; servers, mailer tells people, a feed fills ClickHouse for the shops&#x27; reports, and Flink looks for fraud across payments. Another process seals every entry into a signed log, and Spark and Iceberg keep all of history in a data lake. Everything is watched with OpenTelemetry, Prometheus, Loki, Tempo, Pyroscope and Grafana. On Kubernetes, Istio encrypts what services say to each other, Vault gives out database logins that last an hour, KEDA adds workers when queues grow, and Argo Rollouts releases to a few customers first."></picture>

**Read next:** [Life of a payment](life-of-a-payment.md) · [Ledger](the-books.md) · [Performance](performance.md) · [Reliability](reliability.md) · [Hosting](hosting.md) · [Security](security.md)

## Services

| Service | Responsible for | Never |
| --- | --- | --- |
| [`core`](../../ruby/core/README.md) | Balances, journals, orders, payments, payouts and their rules | Calls Stripe |
| [`edge_api`](../../ruby/edge_api/README.md) | Authentication, API keys, rate limits, REST and GraphQL APIs | Stores payment state |
| [`orchestrator`](../../ruby/orchestrator/README.md) | Long-running workflows for payments, refunds, payouts and disputes, and scheduled jobs | Decides an outcome |
| [`stripe_bridge`](../../ruby/stripe_bridge/README.md) | All calls to Stripe and all webhooks from it | Runs with live keys |
| [`webhook_dispatcher`](../../ruby/webhook_dispatcher/README.md) | Webhooks to shops' servers | Changes payment data |
| [`mailer`](../../ruby/mailer/README.md) | Emails and notifications | Sends a duplicate for the same key |
| [`recon`](../../python/packages/jwallet_recon/README.md) | Reconciling the ledger internally and with Stripe | Writes to the ledger |
| `monitor` | Ledger alerts | Writes data |
| [`web`](../../web/README.md) | User interface | Exposes session tokens to page scripts |

Inside `core`, each folder in [`packs`](../../ruby/core/packs) is one module, such as `ledger`, `payments` or `rewards`.
A module can only use the public interface of another, and an automated check enforces this.

### Technology stack

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/stack-dark.svg"><img src="../images/stack-light.svg" width="100%" alt="What jwallet is built with, grouped into the website, services, data and events, analysis, watching it, running it, what is added on Kubernetes, and connections to others."></picture>

## Guarantees

| Guarantee | How | Where |
| --- | --- | --- |
| **Idempotent requests** | The request key is saved in the same transaction as its effect. Rejections are saved too, so a late duplicate of a rejected request cannot succeed | `integration.idempotency_requests` |
| **No double spending** | Balances are locked in a fixed order and checked inside the transaction, which is retried if it conflicts with another | `ledger.balances` |
| **Balanced ledger** | Every journal must sum to zero when it is saved. Entries cannot be changed or deleted, and an hourly job verifies the whole ledger | `ledger.journals`, `ledger.postings` |
| **Reliable events** | Each event is a row saved with its change, then published by the database ([0002](0002-outbox-via-changefeeds.md)) | `integration.outbox` |
| **No duplicate charges** | The attempt ID is saved before Stripe is called, and Stripe's idempotency key is derived from it | `payments.payment_attempts` |
| **Explicit unknown state** | A payment without a response from Stripe stays `UNKNOWN` until Stripe confirms the outcome | [Life of a payment](life-of-a-payment.md#unknown-outcomes-from-stripe) |
| **Automatic recovery** | Every money workflow can be restarted safely. A sweep restarts lost workflows every 5 minutes ([0010](0010-resumable-workflows-and-one-recovery-sweep.md)) | `RecoverySweepWorkflow` |
| **Complete Stripe events** | Events are stored once by ID and retried until applied. Every 15 minutes, our list is compared with Stripe's | `integration.stripe_events` |
| **No duplicate emails** | One row per key, saved with its change. After an unknown outcome, the email is resent only while the provider still remembers the key | `integration.emails` |

## Decisions

Each record covers the context, the decision and its trade-offs.

**Foundations**

| | |
| --- | --- |
| [0001](0001-ruby-core-python-edges.md) | Ruby for money services, free-threaded Python for analysis |
| [0002](0002-outbox-via-changefeeds.md) | Transactional outbox published through CockroachDB changefeeds |
| [0003](0003-python-is-read-only-for-money.md) | Read-only ledger access for Python, with the GIL disabled |
| [0004](0004-ruby-to-python-job-handoff.md) | Job handoff from Ruby to Python through a database table |
| [0005](0005-temporal-own-postgres.md) | Separate Postgres database for Temporal |
| [0007](0007-sequel-for-ruby-data-access.md) | Sequel for data access in Ruby |
| [0026](0026-events-have-fixed-shapes.md) | Versioned event schemas |
| [0009](0009-self-hosted-observability.md) | Self-hosted observability and ledger monitoring |
| [0027](0027-features-have-switches.md) | Feature flags |
| [0033](0033-who-may-do-what-is-in-one-place.md) | Centralised permissions with Cedar |
| [0034](0034-we-can-see-which-code-is-busy.md) | Continuous profiling |
| [0010](0010-resumable-workflows-and-one-recovery-sweep.md) | Resumable money workflows and a recovery sweep |
| [0030](0030-services-prove-who-they-are.md) | Service mesh with mutual TLS |
| [0036](0036-workers-follow-their-queues.md) | Queue-based autoscaling |
| [0039](0039-database-logins-that-expire.md) | Expiring database credentials |

**Payments and ledger**

| | |
| --- | --- |
| [0006](0006-stripe-connect-funds-flow.md) | Stripe Connect with separate charges and transfers |
| [0008](0008-stripe-billing-for-plans.md) | Stripe Billing for plan charges |
| [0011](0011-bank-top-ups.md) | Bank top-ups with partial early availability |
| [0016](0016-fraud-checks.md) | Fraud scoring before money moves |
| [0022](0022-reports-are-sums-of-the-ledger.md) | Reports as daily sums of the ledger |
| [0023](0023-the-books-are-sealed.md) | Tamper-evident ledger log |
| [0024](0024-payments-that-arrive-together-share-a-transaction.md) | Group commit for concurrent payments |
| [0025](0025-a-shop-can-change-databases-while-it-sells.md) | Live shop migration between databases |
| [0028](0028-fraud-across-payments.md) | Cross-payment fraud detection with Flink |
| [0029](0029-a-ledger-engine-of-our-own.md) | Experimental ledger engine |
| [0031](0031-a-new-version-must-give-the-same-answers.md) | Shadow testing of new versions |
| [0032](0032-reports-from-clickhouse.md) | Real-time reports in ClickHouse |
| [0035](0035-losing-a-region-loses-nothing.md) | Multi-region database |
| [0037](0037-cells.md) | Cell-based architecture |
| [0038](0038-new-versions-prove-themselves.md) | Canary releases |
| [0040](0040-a-lake-for-all-of-history.md) | Data lake with Spark and Iceberg |

**Product**

| | |
| --- | --- |
| [0012](0012-rewards-are-ledger-money.md) | Rewards as ledger money instead of points |
| [0013](0013-customers-are-asked.md) | Customer consent for data sharing and messages |
| [0014](0014-subscriptions-are-ordinary-orders.md) | Subscriptions as recurring orders |
| [0015](0015-savings-pots.md) | Savings pots as separate accounts |
| [0017](0017-prepaid-money-is-owed.md) | Prepaid money as a liability |
| [0018](0018-prepaid-deals.md) | Prepaid deals as orders |
| [0019](0019-a-gift-card-is-its-code.md) | Gift cards as bearer codes |
| [0020](0020-discount-codes-change-the-price.md) | Discount codes as price changes |
| [0021](0021-planned-payments.md) | Scheduled payments |
