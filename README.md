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
<summary><b>More demos</b></summary>
<br>

All of these are live, and also run locally with [`make demo`](#getting-started). [Where each feature runs](docs/architecture/hosting.md#feature-availability).

| Page | What it shows |
| --- | --- |
| [Fraud detection](https://j-wallet.duckdns.org/demo/thief) | $240 is stolen and passed between accounts, and Flink spots the pattern |
| [Ledger race](https://j-wallet.duckdns.org/demo/race) | CockroachDB and our own ledger engine each recording 50,000 payments, replayed at real speed |
| [Region failure](https://j-wallet.duckdns.org/demo/region) | The loss of any one of three simulated regions, from recorded runs |
| [Cell failure](https://j-wallet.duckdns.org/demo/cells) | One of three cells failing or overloading, from recorded runs |

</details>

## Architecture

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/system-dark.svg"><img src="docs/images/readme/system-light.svg" width="100%" alt="How jwallet works, in six steps. 1: customers and shops use the Next.js website. 2: the website, like a shop's own server, calls the API on Rails. 3: the API calls core, in Ruby, the only service that moves money. 4: core commits to the ledger in CockroachDB. 5: the API starts Temporal workflows, which call Stripe and report to core. 6: committed events go to Kafka, and from there to webhooks and emails, to ClickHouse for reports and to Flink for fraud detection."></picture>

1. Customers and shops use the website.
2. The website calls the API (`edge_api`), as a shop's own server can. It checks logins, permissions and rate limits.
3. The API calls `core`.
4. `core` commits the payment and its event in one `SERIALIZABLE` transaction.
5. Slow work, such as calls to Stripe, runs in workflows that resume after a crash.
6. Committed events go to Kafka, and from there to webhooks, emails, reports and fraud detection.

The [full diagram](docs/architecture/README.md) adds reconciliation, the signed log, the data lake, monitoring and the Kubernetes add-ons.

**Design rules**

- **Only `core` moves money.** No other service writes balances, ledger entries or payment states.
- **Python has read-only access to the ledger,** enforced by its database permissions.
- **No network calls inside a database transaction.**
- **Idempotency, double-spend protection and balanced books** are three separate mechanisms, each with its own tests.

### Technology stack

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/stack-dark.svg"><img src="docs/images/readme/stack-light.svg" width="100%" alt="What jwallet is built with. Website and APIs: Next.js, TypeScript, Tailwind, GraphQL, gRPC. Services: Ruby, Rails, Python, Temporal, Cedar. Data and events: CockroachDB, Kafka, Redis, Postgres, Apicurio. Analytics: ClickHouse, Flink, Spark, Iceberg, SeaweedFS. Observability: OpenTelemetry, Prometheus, Grafana, Loki, Tempo, Pyroscope. Kubernetes: Kubernetes, Istio, Vault, KEDA, Argo Rollouts, k3s. Hosting: Docker, Oracle Cloud, AWS, OpenTofu. Integrations: Stripe, Resend, WooCommerce, Xero, QuickBooks."></picture>

### Ledger

Every movement of money is an entry whose lines sum to zero, and the database rejects any other. This is a $50.00 sale.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/books-dark.svg"><img src="docs/images/readme/books-light.svg" width="100%" alt="A fifty dollar sale in the ledger. The entry has three lines that sum to zero: minus 50.00 owed by Stripe, plus 48.05 pending for the shop, and plus 1.95 as jwallet's fee. The shop's 48.05 then moves from pending to available, to on its way, to the shop's bank, with one balanced entry for each step."></picture>

**Read more:** [Architecture and 40 design decisions](docs/architecture/README.md) · [Life of a payment](docs/architecture/life-of-a-payment.md) · [All six entries of this sale](docs/architecture/the-books.md)

## Engineering

### Correctness

The design is model-checked with TLA+, and the running system is tested under random failures, in the style of Jepsen.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/proving-dark.svg"><img src="docs/images/readme/proving-light.svg" width="100%" alt="Two kinds of correctness checks. Model checking covers the design: every possible order of events, up to 2,419,427 states in one model, with no rule broken. Fault injection covers the running system: 24 clients move money through core and CockroachDB while servers are killed, frozen and isolated, 65 faults in all. A checker replays the 5,525 confirmed operations and finds 0 errors. All bugs planted to test the checks were found."></picture>

- **Idempotent requests.** Every step has a unique key, so a retry never charges twice.
- **Tamper-evident ledger.** Entries are also written to a signed, append-only log. It exposed all 10 kinds of tampering we tried.
- **A bug found by the model.** A payout that had already been sent could have been returned to the shop. It was fixed before it ever happened.

**Read more:** [Correctness](docs/correctness.md) · [Signed log](docs/architecture/the-books.md#signed-log)

### Throughput

Concurrent payments are committed as a group in one transaction. This raised throughput from 108 to 754 payments a second on one 4-core machine, without delaying a payment that arrives alone.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/together-dark.svg"><img src="docs/images/readme/together-light.svg" width="100%" alt="Group commit. Before, each payment had its own transaction, at most 108 payments a second. Now all waiting payments share one transaction, at most 754 payments a second on the same 4-core machine, about seven times as many."></picture>

- **Load shedding.** At twice the capacity, browsing requests are rejected within 0.9 seconds so that payments still go through.
- **Fast reports.** One month of data for a shop with 1.5 million sales loads in 80 ms from ClickHouse, including sales from a second ago.
- **Large datasets.** With 44 million payments in the ledger, a payment takes 112 ms.
- **Custom ledger engine.** An experiment that handles about 10 times as many payments a second, running alongside the real ledger.

**Read more:** [Performance](docs/architecture/performance.md) · [Ledger engine](docs/architecture/0029-a-ledger-engine-of-our-own.md) · [Data lake](docs/architecture/0040-a-lake-for-all-of-history.md)

### Fault tolerance

We killed 19 components one after another on a single-machine Kubernetes cluster, under live traffic. Every request was answered, and no confirmed payment was lost.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/everything-dark.svg"><img src="docs/images/readme/everything-light.svg" width="100%" alt="The 19 components that were killed one after another, one every 25 seconds, while customers paid: core, API, CockroachDB, Redis, Kafka, Temporal, Postgres, ClickHouse, Flink, Spark, SeaweedFS, Apicurio, Vault, Istio, node proxy, KEDA, Argo, monitoring, workers. In each of two runs all 7,810 requests were answered, 97.6 and 96.1 percent of them on the first try, and 0 of 2,329 confirmed transactions were lost."></picture>

- **Region failover.** Losing the primary of three simulated regions stopped payments for 6.3 seconds. None of 1,178 payments was lost.
- **Cell isolation.** With one of three cells down, all 834 payments in the other two succeeded on the first try.
- **Live migration.** A shop can move to another database while it is trading. In 8 moves, 0 of 3,938 requests failed.

**Read more:** [Reliability](docs/architecture/reliability.md)

### Safe releases

Before a release, the new version replays real requests against a copy of the database. Any difference in its answers, even one cent, blocks the release.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/shadow-dark.svg"><img src="docs/images/readme/shadow-light.svg" width="100%" alt="Shadow testing. Requests recorded from production are replayed against the running version and the new version, each with its own copy of the database. All responses and tables are compared. If they are equal the release continues, and any difference blocks it. All 22 planted bugs were found, and recording adds 7.5 microseconds per request."></picture>

- **Shadow testing.** It caught all 22 bugs we planted in new versions.
- **Canary releases.** A new version starts with 5% of the traffic and rolls back automatically if it performs worse.
- **Feature flags.** Any feature can be turned off everywhere within half a second, and turns itself off if it keeps failing.

**Read more:** [Releases](docs/architecture/reliability.md#releases)

### Security

All permissions are defined in one place: 13 [Cedar](https://www.cedarpolicy.com) policies covering 195 actions. Tests verify that every endpoint enforces them.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/policy-dark.svg"><img src="docs/images/readme/policy-light.svg" width="100%" alt="Authorization. Every request asks three things: who, which action, and on what. Cedar policies inside the service allow or deny it, and anything not explicitly allowed is denied. The example policy forbids people at the till from acting for an inactive shop. 13 policies cover 195 actions, and a decision takes less than 1 microsecond."></picture>

- **Encrypted service mesh.** On Kubernetes, services authenticate with mutual TLS. All 1,263 unauthorised connections we tried were refused.
- **Short-lived credentials.** Vault issues database logins that expire after an hour.
- **Two layers of fraud detection.** Each payment is scored before money moves, and Flink looks for patterns across all payments.

**Read more:** [Security](docs/architecture/security.md)

## Performance

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/speed-dark.svg"><img src="docs/images/readme/speed-light.svg" width="100%" alt="99th percentile latency and its target, in milliseconds. A shop's balance: 27 of 90, A shop creates an order: 48 of 160, Opening a checkout: 50 of 120, Ringing up a sale at the till: 108 of 200, The wallet's home screen: 108 of 250, Sending money: 151 of 300, Paying from the wallet: 178 of 350, Paying out instantly: 226 of 600, Paying at the till: 288 of 500."></picture>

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
