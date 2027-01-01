# <picture><source media="(prefers-color-scheme: dark)" srcset="../images/icons/shieldcheck-dark.svg"><img src="../images/icons/shieldcheck-light.svg" width="26" alt=""></picture> Staying right when things break

Answers get lost, requests arrive twice, and servers can die in the middle of a payment. This page explains why none of these lose or double any money. How
we tested this is in the [scorecard](../scorecard.md) and [the tests](../../test/README.md), and what is proven in [Is the money ever wrong?](../correctness.md).

## Nothing happens twice

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/once-dark.svg"><img src="../images/once-light.svg" width="100%" alt="Why nothing happens twice. The shop&#x27;s request carries an Idempotency-Key, saved with its effect. The Temporal workflow is named after the attempt, so it starts once. Stripe gets a key made from the attempt. Stripe&#x27;s events are stored by id. Kafka consumers remember event ids. Webhook deliveries and emails have one row for each key."></picture>

Every step has its own unique key, so any step can be repeated safely, whatever happened in the others.

## Nothing stays lost

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/recovery-dark.svg"><img src="../images/recovery-light.svg" width="100%" alt="Recovery at five levels. A lost answer is asked for again with the same key. A lost copy of a service is replaced while the others carry on. A lost workflow is started again by a sweep every five minutes. A missed Stripe event is found by comparing with Stripe&#x27;s list every 15 minutes. A lost disk is restored from backups made every 15 minutes. Afterwards the books are added up again."></picture>

- **Workflows can safely start over.** Each step first checks what has already happened
  ([0010](0010-resumable-workflows-and-one-recovery-sweep.md)).
- **We never guess.** When Stripe does not answer, the payment is `UNKNOWN` and the order cannot be paid again
  [until Stripe says](life-of-a-payment.md#when-stripe-does-not-answer).
- **The design was checked, then the system was broken.** TLA+ tries every order of events, and `make torture` kills, freezes and cuts off
  servers while a judge follows every cent: [Is the money ever wrong?](../correctness.md)
- **Regular checks** find and repair anything that got stuck. They run as Temporal schedules:

| Every | What |
| --- | --- |
| Minute | Bank top-ups, subscriptions, planned payments and savings, the status page |
| 5 minutes | Lost payments, refunds, payouts and disputes |
| 10 minutes | Invoice reminders |
| 15 minutes | Finished days for reports, and Stripe's list of events against ours |
| Hour | The whole ledger added up again, Stripe's books against ours, pending money that is due, plan billing, personal data that is too old |
| Day | Payouts, and every sealed entry against [the books](the-books.md) |

## Everything killed in turn

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/everything-dark.svg"><img src="../images/everything-light.svg" width="100%" alt="Everything at once, on one Kubernetes machine with 4 processors. While customers paid, every part was killed without warning, one after another every 25 seconds: core, edge_api, Redis, Kafka, ClickHouse, the schema registry, the data lake and its storage, Flink, Temporal and its database, Vault, the watchers, a proxy, the mesh, KEDA, Argo, the workers and CockroachDB. In two runs all 7,810 requests each were answered, 97.6 and 96.1 percent of them at the first try, and none of 2,329 confirmed money moves was lost. Afterwards the ledger, the sealed log, and the data lake agreed. Cells, regions, shadow testing, the ledger engine and the copies setup were not part of it."></picture>

On one Kubernetes machine with everything that fits on it switched on, `make everything-drill` kills every part while customers pay. All 7,810 requests were
answered in each of two runs, and none of 2,329 confirmed money moves was lost ([scorecard](../scorecard.md#everything-at-once)).

Cells, regions, shadow testing, the ledger engine and the setup with several copies were each tried on their own, never at the same time as the rest, and nothing
ran on a real server or on several machines yet.

## Several copies

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/copies-dark.svg"><img src="../images/copies-light.svg" width="100%" alt="Running several copies on Kubernetes. A load balancer spreads visitors over two to four copies of web, edge_api and core, which Kubernetes adds when their processors pass 600 millicores. edge_api finds every copy of core through a headless service and takes turns. Core knows three CockroachDB servers, each on its own machine; every row is on all three and a commit needs two, so losing one loses nothing."></picture>

`web`, `edge_api` and `core` store nothing themselves, so any copy can answer a request. Kubernetes adds copies when the processors get busy and removes
at most one at a time. Try it on one computer with `make copies`, and break it with `make copies-drill`.

| What was killed | What customers noticed | Payments lost |
| --- | --- | --- |
| A copy of `core` | not noticed | 0 |
| A copy of `edge_api` | not noticed | 0 |
| One of three database servers | a wait of 3 to 5 s | 0 |

Kafka, Redis and Temporal still run as one copy each.

## A whole region can go

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/regions-dark.svg"><img src="../images/regions-light.svg" width="100%" alt="One CockroachDB database over three regions: Singapore, Kuala Lumpur and Jakarta, 8, 17 and 26 milliseconds apart there and back. Each has a copy of core and two database servers. Every row has five copies: two in Singapore, two in Kuala Lumpur, one in Jakarta, and a commit needs three, so it has always left the region where it was made. A load balancer sends customers to the region that leads the ledger, Singapore. If it is lost, Kuala Lumpur leads and customers go there. The regions are simulated on one machine."></picture>

If all three servers are in one place, losing that place loses all of them. So [`db/regions.sql`](../../db/regions.sql) spreads the database over three regions, with core
running in each. A payment is saved in two of them before anyone sees "paid". When the leading region is lost, the next one
takes over automatically, and requests that got no answer are sent there with the same key.

The regions, the distances between them and their loss are simulated on one computer: `make regions regions-drill`.

| What was lost | What customers noticed | Payments lost |
| --- | --- | --- |
| Either of the regions that do not lead | not noticed | 0 |
| The region that leads | a wait of 6 to 10 s | 0 |
| The region that leads, cut off from the others | a wait of 4 to 5 s | 0 |

If two regions are lost at once, payments stop until one is back. Even then, nothing that was confirmed is lost. Only core and the database are in every region
so far ([0035](0035-losing-a-region-loses-nothing.md), [scorecard](../scorecard.md#losing-a-whole-region)).

## Releases nobody notices

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/release-dark.svg"><img src="../images/release-light.svg" width="100%" alt="A release. Migrations are checked first: they may not break the version that is running, and can be run again. A backup is taken, the new tables and columns are added, then one service at a time is replaced: the new copy has to be ready before the old one stops, and the old one finishes what it is doing. If a service does not come up, the release before is put back by itself. With one service at a time 1 of 13,931 first tries failed, against 69 of 12,525 all at once."></picture>

[`release.sh`](../../deploy/k8s/scripts/release.sh) does all of these steps, and keeps the last three releases so that we can go back. The rules for database changes are in
[`db`](../../db/README.md), and `make check-migrations` enforces them.

### Real requests first, on a copy

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/shadow-dark.svg"><img src="../images/shadow-light.svg" width="100%" alt="Trying a new version first. Customers ask the running core, which also notes requests and answers on a tape in memory. The database is copied twice, as of one moment. The running version and the new one are then asked the same things, each on its own copy, in a network without a way out. Every answer is compared, then every table. The verdict is ready, not ready, or none, and only ready lets a release go on. All 22 mistakes that were hidden in new versions were found."></picture>

Before customers use a new version of `core`, we can send it the requests that the running version is getting, on a private copy of the database. Every answer
and every table is compared, and one cent of difference stops the release. All 22 mistakes put in on purpose were found
([0031](0031-a-new-version-must-give-the-same-answers.md)).

### A few customers first

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/canary-dark.svg"><img src="../images/canary-light.svg" width="100%" alt="A gradual release on Kubernetes. Requests from the website and from shops go through Istio&#x27;s waypoint proxy, which sends 95% to the old version and 5% to the new one. Prometheus compares the two at the same moment: failed, refused and slow calls, crashes, and whether the books still add up. Argo Rollouts asks every 15 seconds. No worse eight times in a row: the new version goes to 25%, to 50%, to everybody. Worse twice in a row: the old version, which never stopped, has everything back within seconds. Too quiet to tell for half an hour: a person decides."></picture>

A version can start without errors and still be wrong. On Kubernetes a new version of `core` or `edge_api` gets 5% of the requests first, and more only
while it is no worse than the old one beside it. We broke seven versions on purpose. Each was stopped automatically, and no payment was lost. How it decides is in
[0038](0038-new-versions-prove-themselves.md), how to use it in [`deploy/k8s`](../../deploy/k8s/README.md#gradual-releases). The live demo runs on
Compose and replaces one service at a time.

## A feature can be switched off

Staff can switch a feature on for one shop first, and off for everyone within half a second. A feature that keeps failing switches itself off, and what
customers already bought keeps working. When we broke the fast way of paying on purpose, 16 of 200 buyers had to try again, and all 200
paid exactly once. Decision and measurements: [0027](0027-features-have-switches.md).

## Workers follow their queues

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/workers-dark.svg"><img src="../images/workers-light.svg" width="100%" alt="Workers follow their queues. Payments become events in Kafka. One kind of worker notes which shops to tell, another sends the webhooks, a third turns events into emails. KEDA counts the events nobody has read in Kafka, and asks the money monitor how many webhooks are due, and tells Kubernetes how many workers that needs: from one to four or six. In a rush of 15,000 webhooks all were delivered after 82 seconds instead of 119, and none was lost."></picture>

In a rush, KEDA starts more workers for webhooks and emails, depending on how many are waiting, and removes them slowly afterwards. This works on Kubernetes only
([0036](0036-workers-follow-their-queues.md), [scorecard](../scorecard.md#workers-that-follow-their-queues)).

## A shop can change databases while it sells

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/moving-dark.svg"><img src="../images/moving-light.svg" width="100%" alt="Moving a shop between two separate CockroachDB clusters while customers pay it. The mover copies the shop as it was at one moment, follows every change through a changefeed, and compares all rows. Then it switches in four steps: close the old side, let the copy hear the last changes, compare the balances, open the new side. That takes 0.33 to 0.44 seconds, and payments that arrive meanwhile wait in core. If the mover dies, a waiting payment undoes the switch after 1.5 seconds. Afterwards the changes flow the other way, so the shop can go back."></picture>

A shop can move to a separate CockroachDB cluster and back while its customers pay, after
[Stripe's design](https://stripe.dev/blog/how-stripes-document-databases-supported-99.999-uptime-with-zero-downtime-data-migrations). In
the test none of 3,938 requests failed during 8 switches, and killing the mover at every step lost nothing
([0025](0025-a-shop-can-change-databases-while-it-sells.md), [scorecard](../scorecard.md#moving-a-busy-shop-to-another-database)). So far
this only works for shops whose sales are orders paid from a wallet.

## One copy can break without affecting the others

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/cells-dark.svg"><img src="../images/cells-light.svg" width="100%" alt="jwallet as three cells. The caller, edge_api, holds the router itself: it reads from an id in which cell it was made, lets at most 16 calls wait for one cell, and stops asking a cell that does not answer. Each cell has its own core, its own mover and its own CockroachDB, and shares nothing. Cell A is too busy, so its mover asks cell B for room, copies a shop there and switches it over while it sells. Money from a wallet in one cell to a shop in another crosses in three steps. Nothing stands in the middle that could take all three down."></picture>

jwallet can run as several cells, each a complete copy with its own database, shops and wallets. In the test one of three was killed, then frozen, then
had only its database frozen. All 834 payments that did not need the broken cell were answered at the first try. A cell that is too busy sends shops to the
others by itself ([0037](0037-cells.md), [scorecard](../scorecard.md#three-cells-one-of-them-in-trouble)). The live demo is a single cell.

## Events are never dropped

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/events-dark.svg"><img src="../images/events-light.svg" width="100%" alt="Core writes the business change and an outbox row in one transaction. Two CockroachDB changefeeds publish the rows to two Kafka topics, keyed so that one entity&#x27;s events stay in order. webhook_dispatcher writes one delivery for each endpoint, claims it with a 60 second lease and sends it signed, with up to 20 tries over about three days. mailer writes one row for each message and sends it through Resend, SMTP or Web Push."></picture>

Each event is a row that is saved together with the change it describes ([0002](0002-outbox-via-changefeeds.md)). CockroachDB publishes that row itself, so a change
can never be saved without its event. Shops now hear about a payment after 0.18 s, down from 16.6 s.

## Problems are noticed

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/watching-dark.svg"><img src="../images/watching-light.svg" width="100%" alt="Prometheus reads metrics from every service. Logs and OpenTelemetry traces go through Alloy, which hides personal data, to Loki and Tempo. Ruby services say 19 times a second which line they are running, and CockroachDB which statement; Pyroscope adds it up. The monitor, in Python, reads the books every few seconds and reports to Prometheus as well. Its 74 alert rules go to Alertmanager and on to Slack or Discord, and every alert links to a runbook. Grafana shows all of it: find a payment, money, services, infrastructure, fraud, releases and processor time."></picture>

One trace follows a payment from the button to the shop's server. Personal data is removed before logs are stored. A
[separate monitor](0009-self-hosted-observability.md) reads the ledger, because a payment can be stuck while every service looks healthy.
Each alert links to its [runbook](../runbooks/README.md).
