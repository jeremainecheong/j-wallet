# <picture><source media="(prefers-color-scheme: dark)" srcset="../images/icons/shieldcheck-dark.svg"><img src="../images/icons/shieldcheck-light.svg" width="26" alt=""></picture> Reliability

How jwallet avoids losing or duplicating money when responses are lost, requests are repeated or servers fail. For results, see the
[scorecard](../scorecard.md). For tests and proofs, see [the tests](../../test/README.md) and [Correctness](../correctness.md).

## Idempotency

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/once-dark.svg"><img src="../images/once-light.svg" width="100%" alt="Idempotency at every step. The shop's request carries an Idempotency-Key, committed with its effect. The Temporal workflow is named after the attempt, so it starts once. Stripe gets a key made from the attempt. Stripe's events are stored by ID. Kafka consumers record event IDs and skip duplicates. Webhook deliveries and emails have one row for each key."></picture>

Every step has its own unique key, so each can be retried independently.

## Automatic recovery

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/recovery-dark.svg"><img src="../images/recovery-light.svg" width="100%" alt="Recovery from six failures. A lost response is retried with the same idempotency key. A crashed replica is replaced while the others keep serving. A lost database node leaves two that keep a majority. A lost workflow is restarted by a sweep every five minutes. A missed Stripe event is found by comparing with Stripe's list every 15 minutes. A lost disk is restored from backups made every 15 minutes. After each drill the ledger is checked."></picture>

- **Resumable workflows.** Each step first checks what has already been done
  ([0010](0010-resumable-workflows-and-one-recovery-sweep.md)).
- **Explicit unknown state.** Without a response from Stripe, the payment is `UNKNOWN` and the order cannot be paid again
  [until Stripe confirms the outcome](life-of-a-payment.md#unknown-outcomes-from-stripe).
- **Verified design.** The design is model-checked with TLA+, and `make torture` kills, freezes and isolates
  servers while a checker verifies every transaction ([Correctness](../correctness.md)).
- **Scheduled checks.** Temporal schedules find and repair stuck work:

| Interval | Checks |
| --- | --- |
| 1 minute | Bank top-ups, subscriptions, scheduled payments, savings, status page |
| 5 minutes | Lost payments, refunds, payouts and disputes |
| 10 minutes | Invoice reminders |
| 15 minutes | Daily report totals, comparison with Stripe's event list |
| 1 hour | Full ledger verification, reconciliation with Stripe, release of pending funds, plan billing, deletion of expired personal data |
| 1 day | Payouts, comparison of the signed log with the [ledger](the-books.md) |

## Component failures

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/everything-dark.svg"><img src="../images/everything-light.svg" width="100%" alt="Fault injection with every component on one 4-core Kubernetes machine. While customers paid, every component was killed without warning, one every 25 seconds: core, edge_api, Redis, Kafka, ClickHouse, the schema registry, the data lake and its storage, Flink, Temporal and its database, Vault, the monitoring, a proxy, the mesh, KEDA, Argo, the workers and CockroachDB. In two runs all 7,810 requests each were answered, 97.6 and 96.1 percent of them on the first try, and none of 2,329 confirmed transactions was lost. Afterwards the ledger, the sealed log and the data lake agreed. Cells, regions, shadow testing, the ledger engine and the replicated setup were not included."></picture>

`make everything-drill` kills each component in turn on a single-machine Kubernetes cluster, under live traffic. All 7,810 requests were
answered in each of two runs, and none of 2,329 confirmed transactions was lost ([scorecard](../scorecard.md#full-system-failure-test)).

Cells, regions, shadow testing, the ledger engine and the multi-replica setup were tested separately, not together with the rest. Nothing has
run on a real server or on several machines yet.

## Replication

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/copies-dark.svg"><img src="../images/copies-light.svg" width="100%" alt="Several replicas on Kubernetes. A load balancer spreads visitors over two to four replicas of web, edge_api and core, scaled when their CPU use passes 600 millicores. edge_api finds every replica of core through a headless service and calls them round robin. Core connects to three CockroachDB servers, each on its own machine. Every row is on all three and a commit needs two, so losing one server loses no data."></picture>

`web`, `edge_api` and `core` are stateless, so any replica can handle a request. Kubernetes adds replicas under processor load and removes
at most one at a time. Run it locally with `make copies`, and test failures with `make copies-drill`.

| Failure | Customer impact | Payments lost |
| --- | --- | --- |
| One `core` replica | none | 0 |
| One `edge_api` replica | none | 0 |
| One of three database servers | 3 to 5 s delay | 0 |

Kafka, Redis and Temporal still run as single instances.

## Region failover

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/regions-dark.svg"><img src="../images/regions-light.svg" width="100%" alt="One CockroachDB database over three regions: Singapore, Kuala Lumpur and Jakarta, with round trips of 8, 17 and 26 milliseconds between them. Each has a replica of core and two database servers. Every row has five copies: two in Singapore, two in Kuala Lumpur and one in Jakarta. A commit needs three, so it is always stored in two regions. A load balancer sends customers to Singapore, the region that leads the ledger. If it is lost, Kuala Lumpur takes over. The regions are simulated on one machine."></picture>

[`db/regions.sql`](../../db/regions.sql) spreads the database over three regions, with `core`
running in each. A payment is saved in two regions before it is confirmed. If the primary region fails, the next one
takes over automatically, and unanswered requests are retried there with the same key.

The regions, their network latency and the failures are simulated on one computer: `make regions regions-drill`.

| Failure | Customer impact | Payments lost |
| --- | --- | --- |
| A secondary region | none | 0 |
| The primary region | 6 to 10 s delay | 0 |
| The primary region, isolated from the others | 4 to 5 s delay | 0 |

If two regions fail at once, payments stop until one recovers, without losing confirmed payments. Only `core` and the database run in every region
so far ([0035](0035-losing-a-region-loses-nothing.md), [scorecard](../scorecard.md#region-failover)).

## Releases

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/release-dark.svg"><img src="../images/release-light.svg" width="100%" alt="A release. Migrations are checked first: they must be compatible with the running version and safe to run again. A backup is taken, the new tables and columns are added, then services are updated one at a time: the new replica must be ready before the old one drains its requests and stops. If a service does not become ready, the previous release is restored automatically. With one service at a time 1 of 13,931 requests failed on the first try, against 69 of 12,525 with all at once."></picture>

[`release.sh`](../../deploy/k8s/scripts/release.sh) automates these steps and keeps the last three releases for rollback. Database migration rules are in
[`db`](../../db/README.md) and enforced by `make check-migrations`.

### Shadow testing

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/shadow-dark.svg"><img src="../images/shadow-light.svg" width="100%" alt="Shadow testing. Customers call the running core, which also records requests and responses in memory. The database is copied twice at the same timestamp. The running version and the new one then replay the same requests, each on its own copy, in an isolated network. Every response is compared, then every table. The result is ready, not ready, or no result, and only ready allows a release to continue. All 22 bugs injected into new versions were found."></picture>

A new version of `core` can be tested with the live version's requests, on a private copy of the database. Every response
and table is compared, and a difference of even one cent blocks the release. All 22 planted bugs were found
([0031](0031-a-new-version-must-give-the-same-answers.md)).

### Canary releases

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/canary-dark.svg"><img src="../images/canary-light.svg" width="100%" alt="A canary release on Kubernetes. Requests from the website and from shops go through Istio's waypoint proxy, which sends 95% to the old version and 5% to the new one. Prometheus collects the same metrics for both: errors, rejections, slow calls, crashes and ledger balance checks. Argo Rollouts compares them every 15 seconds. Eight passes in a row move the new version to 25%, then 50%, then 100%. Two failures in a row return all traffic to the old version, which kept running, within seconds. With too little traffic for 30 minutes, the rollout pauses until an operator decides."></picture>

On Kubernetes, a new version of `core` or `edge_api` starts with 5% of the traffic, and gets more only
while it performs no worse than the old one. Seven intentionally broken versions were all rolled back automatically, without losing a payment. Design:
[0038](0038-new-versions-prove-themselves.md). Usage: [`deploy/k8s`](../../deploy/k8s/README.md#gradual-releases). The live demo runs on
Docker Compose and replaces one service at a time.

## Feature flags

Staff can enable a feature for one shop first, and disable it everywhere within half a second. A feature that keeps failing is disabled automatically, and
existing purchases keep working. With group commit broken on purpose, 16 of 200 buyers had to retry, and all 200
paid exactly once ([0027](0027-features-have-switches.md)).

## Autoscaling workers

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/workers-dark.svg"><img src="../images/workers-light.svg" width="100%" alt="Queue-based autoscaling. Payments become events in Kafka. The webhook dispatcher records which shops to notify, the webhook delivery worker sends the webhooks, and the mail consumer turns events into emails. KEDA reads the consumer lag from Kafka and the number of due webhooks from the monitor, and scales each worker from one to four or six replicas. In a burst of 15,000 webhooks all were delivered after 82 seconds instead of 119, and none was lost."></picture>

On Kubernetes, KEDA scales the webhook and email workers with the length of their queues, and scales down gradually
([0036](0036-workers-follow-their-queues.md), [scorecard](../scorecard.md#autoscaling-workers)).

## Live shop migration

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/moving-dark.svg"><img src="../images/moving-light.svg" width="100%" alt="Moving a shop between two separate CockroachDB clusters while customers pay it. The mover copies a snapshot of the shop, follows every change through a changefeed, and compares all rows. The cutover has four steps: close the source, drain the last changes, check the balances, open the target. It takes 0.33 to 0.44 seconds, and payments that arrive meanwhile wait in core. If the mover crashes, a waiting payment rolls the cutover back after 1.5 seconds. Afterwards changes are replicated the other way, so the shop can move back."></picture>

A shop can move to a separate CockroachDB cluster and back while its customers pay, after
[Stripe's design](https://stripe.dev/blog/how-stripes-document-databases-supported-99.999-uptime-with-zero-downtime-data-migrations). In
tests, none of 3,938 requests failed during 8 moves, and killing the migration at every step lost no data
([0025](0025-a-shop-can-change-databases-while-it-sells.md), [scorecard](../scorecard.md#live-shop-migration)). It
currently supports only shops whose sales are paid from a wallet.

## Cells

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/cells-dark.svg"><img src="../images/cells-light.svg" width="100%" alt="jwallet as three cells. The router runs inside edge_api: it reads the cell from the ID, allows at most 16 waiting calls per cell, and stops calling a cell that does not respond. Each cell has its own core, mover and CockroachDB, and shares nothing. Cell A is overloaded, so its mover offers a shop to cell B, copies it there and switches it over while it keeps selling. Money from a wallet in one cell to a shop in another moves in three steps. No shared component can take all three cells down."></picture>

jwallet can run as several cells, each a complete deployment with its own database, shops and wallets. We killed one of three cells, then froze it, then
froze only its database. All 834 payments that did not involve the failed cell succeeded on the first try. Overloaded cells move shops to
other cells automatically ([0037](0037-cells.md), [scorecard](../scorecard.md#cells)). The live demo is a single cell.

## Event delivery

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/events-dark.svg"><img src="../images/events-light.svg" width="100%" alt="Core writes the business change and an outbox row in one transaction. Two CockroachDB changefeeds publish the rows to two Kafka topics, keyed so that one entity&#x27;s events stay in order. webhook_dispatcher writes one delivery for each endpoint, claims it with a 60 second lease and sends it signed, with up to 20 tries over about three days. mailer writes one row for each message and sends it through Resend, SMTP or Web Push."></picture>

Each event is a row saved in the same transaction as its change, and CockroachDB publishes it ([0002](0002-outbox-via-changefeeds.md)). A change
can therefore never be saved without its event. Shops are notified of a payment after 0.18 s, down from 16.6 s.

## Monitoring

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/watching-dark.svg"><img src="../images/watching-light.svg" width="100%" alt="Prometheus collects metrics from every service. Logs and OpenTelemetry traces go through Alloy, which removes personal data, to Loki and Tempo. Pyroscope samples the Ruby services 19 times a second and CockroachDB by statement. The monitor, in Python, checks the ledger every few seconds and reports to Prometheus as well. Its 74 alert rules go to Alertmanager and on to Slack or Discord, and every alert links to a runbook. Grafana has dashboards for payments, money, services, infrastructure, fraud, releases and CPU profiles."></picture>

Each payment has one trace across all services. Personal data is removed before logs are stored. A
[separate monitor](0009-self-hosted-observability.md) checks the ledger for stuck payments, which service health checks would miss.
Every alert links to its [runbook](../runbooks/README.md).
