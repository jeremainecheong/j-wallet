<p align="center">
  <img src="docs/images/hero.webp" width="100%" alt="jwallet. Big chain loyalty, for every shop. Customers pay, earn and order ahead, all in one. A green leather wallet holds a jwallet card and the cards of three shops, and a phone beside a till says: Paid $8.00, your next visit is on us.">
</p>

<p align="center">
  <a href="https://j-wallet.duckdns.org/demo"><b>Live demo</b></a> &nbsp;·&nbsp;
  <a href="#features"><b>Features</b></a> &nbsp;·&nbsp;
  <a href="#architecture"><b>Architecture</b></a> &nbsp;·&nbsp;
  <a href="#engineering"><b>Engineering</b></a> &nbsp;·&nbsp;
  <a href="#getting-started"><b>Getting started</b></a> &nbsp;·&nbsp;
  <a href="#credits"><b>Credits</b></a> &nbsp;·&nbsp;
  <a href="docs/README.md"><b>Docs</b></a>
</p>

**jwallet is a loyalty and payments app for shops of any size.** Customers pay, earn rewards and order ahead in one app. Shops get a till, an online store and
payouts to their bank.

It runs on a complete payments platform with a double-entry ledger, built to stay correct through lost responses, duplicate requests and server failures.

> [!NOTE]
> This is a demo. All shops and customers are fictional, and Stripe runs in test mode, so no real money moves.

## Features

<table>
  <tr>
    <td width="50%" valign="top"><img src="docs/images/objects/wallet.webp" width="84" alt=""><br><b>Customer wallet</b><br>Pay by phone, card or balance. Send money, split bills, set up savings pots and track spending.</td>
    <td width="50%" valign="top"><img src="docs/images/objects/gift.webp" width="84" alt=""><br><b>Rewards</b><br>Stamp cards and cash back on every payment method, paid out as real balance instead of points.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><img src="docs/images/objects/bag.webp" width="84" alt=""><br><b>Till and online store</b><br>One product list for both, with stock, order ahead, tips, staff PINs and multiple locations.</td>
    <td width="50%" valign="top"><img src="docs/images/objects/card.webp" width="84" alt=""><br><b>More ways to sell</b><br>Subscriptions, passes, gift cards, prepaid deals, invoices, payment links and an embeddable pay button.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><img src="docs/images/objects/bank.webp" width="84" alt=""><br><b>Payouts</b><br>Daily or instant, with every sale, refund and fee itemised to the cent.</td>
    <td width="50%" valign="top"><img src="docs/images/objects/shield.webp" width="84" alt=""><br><b>Fraud and disputes</b><br>Every payment is scored before money moves. Suspicious ones go to manual review.</td>
  </tr>
</table>

<p align="center"><img src="docs/images/till.webp" width="100%" alt="The till with pictures of what the shop sells and the sale being rung up, next to the same items in the shop's online store on a phone."></p>
<p align="center"><img src="docs/images/shop.webp" width="49%" alt="The shop's side: how many customers come back, and the sales report."> <img src="docs/images/phones.webp" width="49%" alt="The customer's side on a phone: the wallet, the cards in it, spending by month and savings pots."></p>

See the [full feature list](docs/features.md).

## Live demo

Open the [demo](https://j-wallet.duckdns.org/demo) and press **Start** for a two-minute tour, or explore as a customer, a shop or an operator.

<img src="docs/images/engine.webp" width="100%" alt="The engine page after a burst of 500 payments between twelve wallets, with answers lost on purpose and the total unchanged, next to the page that replays a shop moving to another database.">

| Page | What it shows |
| --- | --- |
| [Engineering](https://j-wallet.duckdns.org/engineering) | One payment traced across the system |
| [Engine](https://j-wallet.duckdns.org/demo/engine) | Up to 500 concurrent payments with injected failures, and a total that never changes |
| [Shop migration](https://j-wallet.duckdns.org/demo/move) | A recorded move to another database while customers were paying |
| [Ledger log](https://j-wallet.duckdns.org/books) | The signed, append-only record of every ledger entry |

The demo resets daily at 4 AM Singapore time and is offline for a few minutes while it does.

<details>
<summary><b>More demos, available locally</b></summary>
<br>

The live demo is a few releases behind the code. Until its next release, run these with [`make demo`](#getting-started). [What is live and what is not](docs/architecture/hosting.md#feature-availability).

| Page | What it shows |
| --- | --- |
| `/demo/thief` | Fraud detection: $240 is stolen and passed between accounts, and Flink spots the pattern |
| `/demo/race` | CockroachDB and our own ledger engine each recording 50,000 payments, replayed at real speed |
| `/demo/region` | The loss of any one of three simulated regions, from recorded runs |
| `/demo/cells` | One of three cells failing or overloading, from recorded runs |

</details>

## Architecture

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/system-dark.svg"><img src="docs/images/system-light.svg" width="100%" alt="The architecture of jwallet. Customers, shops and staff reach the Next.js website through an HTTPS proxy; a shop's own server calls the REST API. Both end at edge_api on Rails, which keeps rate limits and sessions in Redis and calls core over gRPC. Core, in Ruby, is the only service that moves money and writes to CockroachDB. Temporal runs the long-running workflows: the orchestrator reports to core, and stripe_bridge is the only service that calls Stripe. Changefeeds publish committed changes to Kafka, with schemas checked by a registry. From there webhook_dispatcher notifies shops' servers, mailer notifies customers, a feed fills ClickHouse for the shops' reports, and Flink detects fraud across payments. Another process adds every entry to a signed log, and Spark and Iceberg keep the full history in a data lake. Monitoring uses OpenTelemetry, Prometheus, Loki, Tempo, Pyroscope and Grafana. On Kubernetes, Istio encrypts traffic between services, Vault issues database credentials that last an hour, KEDA scales workers with their queues, and Argo Rollouts runs canary releases."></picture>

1. The website and shops' servers connect over HTTPS.
2. `edge_api` handles authentication and rate limits, then calls `core`.
3. `core` commits the change and its event in one `SERIALIZABLE` transaction.
4. Long-running work, such as calls to Stripe, runs in Temporal workflows that resume after a crash.
5. CockroachDB publishes committed events to Kafka.
6. Consumers deliver webhooks, emails and notifications.

**Design rules**

- **Only `core` moves money.** No other service writes balances, ledger entries or payment states.
- **Python has read-only access to the ledger,** enforced by its database permissions.
- **No network calls inside a database transaction.**
- **Idempotency, double-spend protection and balanced books** are three separate mechanisms, each with its own tests.

### Technology stack

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/stack-dark.svg"><img src="docs/images/stack-light.svg" width="100%" alt="What jwallet is built with, grouped into the website, services, data and events, analysis, observability, infrastructure, Kubernetes add-ons and integrations."></picture>

### Ledger

A $50.00 sale, from the customer's card to the shop's bank. Each row is one journal entry, and the database rejects any entry that does not sum to zero.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/books-dark.svg"><img src="docs/images/books-light.svg" width="100%" alt="A fifty dollar sale as six journals: card_capture, stripe_settlement, funds_release, payout_initiated, payout_transferred and payout_paid. Each row sums to zero. At the end every intermediate account is back at zero, the shop's bank has $48.05, and the platform has earned $1.95 and paid Stripe $1.75, leaving 20 cents."></picture>

**Read more:** [Architecture and 40 design decisions](docs/architecture/README.md) · [Life of a payment](docs/architecture/life-of-a-payment.md) · [Ledger](docs/architecture/the-books.md)

## Engineering

### Correctness

The design is model-checked with TLA+, and the running system is tested under random failures, in the style of Jepsen.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/proving-dark.svg"><img src="docs/images/proving-light.svg" width="100%" alt="How correctness is checked. Proven: five kinds of TLA+ model explore every order of events in a small system, the largest 2,419,427 states, and all 21 injected bugs are found. Tested: 24 clients move money between a few wallets while database servers, replicas of core, the network and clocks fail at random, and a checker replays everything in the database's own order. 65 faults, 5,525 confirmed operations, none wrong. Monitored: every cent in transit belongs to an open payout, refund, hold or dispute, or an alert is raised."></picture>

- **Idempotent requests.** Every step has a unique key, so a retry never charges twice.
- **Tamper-evident ledger.** Entries are also written to a signed, append-only log. It exposed all 10 kinds of tampering we tried.
- **A bug found by the model.** A payout that had already been sent could have been returned to the shop. It was fixed before it ever happened.

**Read more:** [Correctness](docs/correctness.md) · [Signed log](docs/architecture/the-books.md#signed-log)

### Throughput

Concurrent payments are committed as a group in one transaction. This raised throughput from 108 to 754 payments a second on one 4-core machine, without delaying a payment that arrives alone.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/together-dark.svg"><img src="docs/images/together-light.svg" width="100%" alt="Group commit. Before, each payment made 18 round trips to the database and its own commit: 108 a second at most. Now a free lane takes all waiting payments and commits them in one SERIALIZABLE transaction with 7 round trips: 754 a second. A single payment does not wait for a batch. If a wallet is in use by the other lane, its payment waits for the next batch. Each payment keeps its own journal, event and idempotency key."></picture>

- **Load shedding.** At twice the capacity, browsing requests are rejected within 0.9 seconds so that payments still go through.
- **Fast reports.** One month of data for a shop with 1.5 million sales loads in 80 ms from ClickHouse, including sales from a second ago.
- **Large datasets.** With 44 million payments in the ledger, a payment takes 112 ms.
- **Custom ledger engine.** An experiment that handles about 10 times as many payments a second, running alongside the real ledger.

**Read more:** [Performance](docs/architecture/performance.md) · [Ledger engine](docs/architecture/0029-a-ledger-engine-of-our-own.md) · [Data lake](docs/architecture/0040-a-lake-for-all-of-history.md)

### Fault tolerance

We killed 19 components one after another on a single-machine Kubernetes cluster, under live traffic. Every request was answered, and no confirmed payment was lost.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/everything-dark.svg"><img src="docs/images/everything-light.svg" width="100%" alt="Fault injection with every component on one 4-core Kubernetes machine. While customers paid, every component was killed without warning, one every 25 seconds: core, edge_api, Redis, Kafka, ClickHouse, the schema registry, the data lake and its storage, Flink, Temporal and its database, Vault, the monitoring, a proxy, the mesh, KEDA, Argo, the workers and CockroachDB. In two runs all 7,810 requests each were answered, 97.6 and 96.1 percent of them on the first try, and none of 2,329 confirmed transactions was lost. Afterwards the ledger, the sealed log and the data lake agreed. Cells, regions, shadow testing, the ledger engine and the replicated setup were not included."></picture>

- **Region failover.** Losing the primary of three simulated regions stopped payments for 6.3 seconds. None of 1,178 payments was lost.
- **Cell isolation.** With one of three cells down, all 834 payments in the other two succeeded on the first try.
- **Live migration.** A shop can move to another database while it is trading. In 8 moves, 0 of 3,938 requests failed.

**Read more:** [Reliability](docs/architecture/reliability.md)

### Safe releases

Before a release, the new version replays real requests against a copy of the database. Any difference in its answers, even one cent, blocks the release.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/shadow-dark.svg"><img src="docs/images/shadow-light.svg" width="100%" alt="Shadow testing. Customers call the running core, which also records requests and responses in memory. The database is copied twice at the same timestamp. The running version and the new one then replay the same requests, each on its own copy, in an isolated network. Every response is compared, then every table. The result is ready, not ready, or no result, and only ready allows a release to continue. All 22 bugs injected into new versions were found."></picture>

- **Shadow testing.** It caught all 22 bugs we planted in new versions.
- **Canary releases.** A new version starts with 5% of the traffic and rolls back automatically if it performs worse.
- **Feature flags.** Any feature can be turned off everywhere within half a second, and turns itself off if it keeps failing.

**Read more:** [Releases](docs/architecture/reliability.md#releases)

### Security

All permissions are defined in one place: 13 [Cedar](https://www.cedarpolicy.com) policies covering 195 actions. Tests verify that every endpoint enforces them.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/policy-dark.svg"><img src="docs/images/policy-light.svg" width="100%" alt="Authorization and feature flags. Thirteen Cedar policies decide 195 actions, inside the calling service, in under a microsecond; anything not allowed by a policy is denied. Every replica of core keeps the feature flags in memory and reads changes twice a second, so a change applies within half a second; a feature that keeps failing is turned off automatically. A flag stops new operations and lets existing ones finish."></picture>

- **Encrypted service mesh.** On Kubernetes, services authenticate with mutual TLS. All 1,263 unauthorised connections we tried were refused.
- **Short-lived credentials.** Vault issues database logins that expire after an hour.
- **Two layers of fraud detection.** Each payment is scored before money moves, and Flink looks for patterns across all payments.

**Read more:** [Security](docs/architecture/security.md)

## Performance

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/speed-dark.svg"><img src="docs/images/speed-light.svg" width="100%" alt="99th percentile latency against its target, in milliseconds. A shop's balance: 27 of 90, A shop creates an order: 48 of 160, Opening a checkout: 50 of 120, Ringing up a sale at the till: 108 of 200, The wallet's home screen: 108 of 250, Sending money: 151 of 300, Paying from the wallet: 178 of 350, Paying out instantly: 226 of 600, Paying at the till: 288 of 500"></picture>

Measured on one 4-core machine and reproducible with `make`. The [scorecard](docs/scorecard.md) lists every result, including missed targets.

**Limitations**

- **Lower throughput with everything enabled.** With the mesh, Vault, Flink, ClickHouse, the data lake and dashboards on one machine, it serves about 20 everyday requests a second.
  The other figures, such as 754 payments a second and the 150 requests a second in the scorecard, were measured without them and in a different setup, so they are not comparable.
- **Not all tested together.** Cells, regions, shadow testing, the ledger engine and the multi-replica setup were tested separately.
- **No production hardware.** Everything was measured on one machine, with simulated regions and network latency.

## Getting started

You need Docker with about 8 GB of memory. Stripe is simulated, so no API keys are required.

```sh
make demo
```

Then open **http://localhost:3000/demo**. The first start takes a few minutes, because it generates six months of sample data.

<details>
<summary><b>Other commands</b></summary>
<br>

| Command | What it does |
| --- | --- |
| `make stack` | Starts an empty platform |
| `make observe` | Adds dashboards, alerts, logs, traces and profiles |
| `make stack FRAUD_WATCH=1` | Adds fraud detection in Flink |
| `make lake` | Adds the data lake to a running stack or demo |
| `make stack STRIPE=sandbox` | Uses the Stripe sandbox, with keys in `.env` (see `.env.example`) |
| `make kind` | Runs on a local Kubernetes cluster |
| `make up migrate seed` | Starts only the databases, for work on one service |
| `make test` | Runs all tests |
| `make stack-down` | Stops everything and keeps the data |

</details>

<details>
<summary><b>Local addresses</b></summary>
<br>

| | |
| --- | --- |
| Website | http://localhost:3000 |
| Developer documentation | http://localhost:3000/docs |
| API | http://localhost:3001 |
| Stripe stand-in | http://localhost:12111 |
| CockroachDB console | http://localhost:8080 |
| Temporal | http://localhost:8233 |
| Kafka | http://localhost:8081 |
| Event shapes | http://localhost:8086 |
| Flink, with `make demo` | http://localhost:8082 |
| Grafana, with `make observe` | http://localhost:3030 |

</details>

**Hosting.** The live demo runs on one free Oracle Cloud server. AWS and Kubernetes are also supported, but have only been tested on a single computer. See the [hosting guide](docs/architecture/hosting.md).

## Credits

jwallet builds on ideas that others published. The main ones:

| Idea | Source |
| --- | --- |
| Idempotent requests | Stripe: [Ben Smith](https://stripe.dev/blog/because-nobody-likes-being-charged-twice), [Brandur Leach](https://stripe.com/blog/idempotency) |
| Ledger that exposes missing money | Stripe: [Ilya Ganelin](https://stripe.dev/blog/ledger-stripe-system-for-tracking-and-validating-money-movement) |
| Live data migration | Stripe: [Jimmy Morzaria and Suraj Narkhede](https://stripe.dev/blog/how-stripes-document-databases-supported-99.999-uptime-with-zero-downtime-data-migrations) |
| Load shedding | Stripe: [Paul Tarjan](https://stripe.com/blog/rate-limiters) |
| Fraud detection across shops | Stripe: [Ryan Drapeau and Inayat Khosla](https://stripe.com/gb/blog/the-ml-flywheel-how-we-continually-improve-our-models-to-reduce-card-testing) |
| Shadow testing | Stripe: [Jacqueline Xu](https://stripe.com/blog/online-migrations). Twitter: [Diffy](https://blog.x.com/engineering/en_us/a/2015/diffy-testing-services-without-writing-tests). GitHub: [Scientist](https://github.com/github/scientist) |
| Group commit | [Flat combining](https://people.csail.mit.edu/shanir/publications/Flat%20Combining%20SPAA%2010.pdf): Danny Hendler, Itai Incze, Nir Shavit and Moran Tzafrir |
| Model checking and failure testing | [TLA+](https://lamport.azurewebsites.net/tla/tla.html): Leslie Lamport. [Jepsen](https://jepsen.io): Kyle Kingsbury |
| Signed, append-only log | [Certificate Transparency](https://www.rfc-editor.org/rfc/rfc9162.html): Ben Laurie, Eran Messeri and Rob Stradling |
| Cells | [AWS](https://docs.aws.amazon.com/wellarchitected/latest/reducing-scope-of-impact-with-cell-based-architecture/reducing-scope-of-impact-with-cell-based-architecture.html), [Slack](https://slack.engineering/slacks-migration-to-a-cellular-architecture/), [Google's Slicer](https://www.usenix.org/conference/osdi16/technical-sessions/presentation/adya) |
| Ledger engine and simulation testing | [TigerBeetle](https://docs.tigerbeetle.com/about/architecture), [FoundationDB](https://apple.github.io/foundationdb/testing.html) |

The [full list](docs/credits.md) covers every source and what we do differently. jwallet is not affiliated with any of them.

## Repository layout

| Folder | Contents |
| --- | --- |
| [`ruby/core`](ruby/core) | Ledger and all money logic |
| [`ruby/edge_api`](ruby/edge_api) | REST and GraphQL APIs |
| [`ruby/orchestrator`](ruby/orchestrator) | Workflows for payments, refunds, payouts, disputes and recovery |
| [`ruby/stripe_bridge`](ruby/stripe_bridge) | Stripe integration |
| [`ruby/webhook_dispatcher`](ruby/webhook_dispatcher), [`ruby/mailer`](ruby/mailer) | Webhooks, emails and notifications |
| [`python`](python/packages) | Reconciliation, monitoring, load tests, the Stripe simulator, [fraud detection](python/fraud_watch) and the [data lake](python/lake) |
| [`web`](web) | Website and [design guidelines](web/DESIGN.md) |
| [`db`](db), [`proto`](proto) | Migrations and service contracts |
| [`sdks`](sdks), [`integrations`](integrations/woocommerce), [`examples`](examples/shop) | Client libraries, WooCommerce plugin and sample shop |
| [`deploy`](deploy) | Compose, Kubernetes, [AWS](deploy/aws) and [Oracle Cloud](deploy/oracle) |
| [`observability`](observability) | Dashboards, alerts, logs, traces and profiles |
| [`test`](test), [`proofs`](proofs) | Cross-service tests and TLA+ models |
| [`docs`](docs) | Architecture, decisions, runbooks and measurements |
