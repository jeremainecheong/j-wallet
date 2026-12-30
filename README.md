<p align="center">
  <img src="docs/images/hero.webp" width="100%" alt="jwallet. Big chain loyalty, for every shop. The till on a tablet, and a customer's wallet on a phone.">
</p>

<p align="center">
  <a href="https://j-wallet.duckdns.org/demo"><b>Live demo</b></a> &nbsp;·&nbsp;
  <a href="#run-it"><b>Run it</b></a> &nbsp;·&nbsp;
  <a href="docs/architecture/README.md"><b>Architecture</b></a> &nbsp;·&nbsp;
  <a href="docs/architecture/life-of-a-payment.md"><b>Life of a payment</b></a> &nbsp;·&nbsp;
  <a href="docs/scorecard.md"><b>Measurements</b></a> &nbsp;·&nbsp;
  <a href="docs/README.md"><b>All documentation</b></a>
</p>

Big chains have an app that keeps people coming back. A small shop has a paper card. **jwallet gives every shop the app:**
customers pay, earn stamps or cash back, and order ahead in one place, and the shop gets a till, an online store and its
money.

Underneath is a complete payments platform with a double-entry ledger, built to stay right when things break: lost answers,
repeated requests, a killed database.

> [!NOTE]
> This is a demonstration. Every shop and customer in it is invented, and Stripe is used in test mode only. No real money moves.

## What it does

<table>
  <tr>
    <td width="33%" valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/art-wallet-dark.svg"><img src="docs/images/icons/art-wallet-light.svg" width="72" alt=""></picture><br><b>A wallet for customers</b><br>Pay by phone, card or balance. Send money, split a bill, save into pots, see where it went.</td>
    <td width="33%" valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/art-coin-dark.svg"><img src="docs/images/icons/art-coin-light.svg" width="72" alt=""></picture><br><b>Rewards that are money</b><br>Stamp cards and cash back on every way of paying. A reward is an amount in the books, never a loose count of points.</td>
    <td width="33%" valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/art-receipt-dark.svg"><img src="docs/images/icons/art-receipt-light.svg" width="72" alt=""></picture><br><b>A till and an online store</b><br>One product list for both, with order ahead, stock, tips, staff PINs and several locations.</td>
  </tr>
  <tr>
    <td valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/art-cards-dark.svg"><img src="docs/images/icons/art-cards-light.svg" width="72" alt=""></picture><br><b>Many ways to sell</b><br>Subscriptions, passes, gift cards, prepaid deals, invoices, payment links and a button for any website.</td>
    <td valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/art-bank-dark.svg"><img src="docs/images/icons/art-bank-light.svg" width="72" alt=""></picture><br><b>Payouts that add up</b><br>Daily or at once. Each payout opens into the sales, refunds and fees behind it, to the cent.</td>
    <td valign="top"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/art-shield-dark.svg"><img src="docs/images/icons/art-shield-light.svg" width="72" alt=""></picture><br><b>Fraud checks and disputes</b><br>Every payment is scored before money moves. Doubtful ones wait for a person, with the reasons shown.</td>
  </tr>
</table>

<p align="center"><img src="docs/images/paying.webp" width="100%" alt="The till shows a code, the customer scans it and pays, and the stamp lands on their card."></p>
<p align="center"><img src="docs/images/shop.webp" width="100%" alt="The shop's side: how many customers come back, and the sales report."></p>
<p align="center"><img src="docs/images/phones.webp" width="100%" alt="The customer's side on a phone: the wallet, an online store, spending by month and savings pots."></p>

## How it is built

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/system-dark.svg"><img src="docs/images/system-light.svg" width="100%" alt="The services of jwallet and how they talk to each other. Core is the only one that moves money."></picture>

| Part | Built with |
| --- | --- |
| Everything that moves money | Ruby 4: gRPC, Temporal, Rails (API only), Karafka, Sequel |
| Everything that checks the money | Python 3.14, free-threaded |
| Website | Next.js, TypeScript, Tailwind CSS |
| Data | CockroachDB, Kafka, Redis |
| Running it | Docker Compose, or Kubernetes on kind or k3s |

Four rules hold everywhere:

1. **Only `core` moves money.** It is the single writer of balances, journals and the state of payments.
2. **Python can look but not touch.** Its database login can read the ledger and cannot write to it.
3. **No network call inside a database transaction.** Whatever talks to Stripe runs in a workflow that can be resumed.
4. **Three guarantees, three mechanisms.** Doing a request once, never spending the same money twice, and books that
   balance each have their own mechanism and their own tests.

More in [Architecture](docs/architecture/README.md), with the reason for each decision.

## Follow the money

A $50.00 sale, from the customer's card to the shop's bank. Each row is one entry in the ledger, and no row can be saved
unless it adds up to zero.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/books-dark.svg"><img src="docs/images/books-light.svg" width="100%" alt="A fifty dollar sale as six ledger entries. Each adds up to zero; the shop's bank receives 48.05 dollars."></picture>

[How the books work](docs/architecture/the-books.md)

## Does it hold up?

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/speed-dark.svg"><img src="docs/images/speed-light.svg" width="100%" alt="The slowest 1 in 100 requests for nine everyday actions, all well inside their targets."></picture>

| We tried | What happened |
| --- | --- |
| Killing `core` with 30 requests a second going through | Nobody noticed. 0 confirmed payments lost |
| Killing the only database server | 4.5 seconds of waiting. 0 confirmed payments lost |
| Twice the traffic one machine can carry | Payments go first. Others hear "try again" within 0.9 seconds |
| Random payments, refunds and lost answers against a second set of books | The two agree to the cent |
| 20 million payments and 87 million ledger lines | Paying stays inside its target. Some pages of the very largest shop do not |

These are measurements from one 4-core machine, repeatable with `make`. The [scorecard](docs/scorecard.md) has all of them,
including what missed its target and what is not proven yet.

## Run it

To look around without installing anything, open the [live demo](https://j-wallet.duckdns.org/demo) and walk in as a customer, a
shop or the back office. It starts afresh every night at 4 AM Singapore time and is closed for a few minutes then.

You need Docker with about 8 GB of memory. Stripe is replaced by an offline stand-in, so there are no keys to get.

```sh
make demo
```

Then open **http://localhost:3000/demo** and walk in as a customer, a shop or the back office. The first start takes a few
minutes, because it lives through six months of invented business.

| To | Run |
| --- | --- |
| Start with an empty platform | `make stack` |
| Add dashboards, alerts, logs and traces | `make observe` |
| Use the Stripe sandbox (keys in `.env`, see `.env.example`) | `make stack STRIPE=sandbox` |
| Run on a local Kubernetes cluster | `make kind` |
| Start only the databases, to work on one service | `make up migrate seed` |
| Run every test suite | `make test` |
| Stop, and keep the data | `make stack-down` |

<details>
<summary>Addresses once it runs</summary>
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
| Grafana, with `make observe` | http://localhost:3030 |

</details>

## Find your way around

| | Folder | What is there |
| --- | --- | --- |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/scale-dark.svg"><img src="docs/images/icons/scale-light.svg" width="20" alt=""></picture> | [`ruby/core`](ruby/core) | The ledger and every rule about money |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/lock-dark.svg"><img src="docs/images/icons/lock-light.svg" width="20" alt=""></picture> | [`ruby/edge_api`](ruby/edge_api) | REST for shops, GraphQL for the website |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/repeat-dark.svg"><img src="docs/images/icons/repeat-light.svg" width="20" alt=""></picture> | [`ruby/orchestrator`](ruby/orchestrator) | Workflows: payments, refunds, payouts, disputes, recovery |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/creditcard-dark.svg"><img src="docs/images/icons/creditcard-light.svg" width="20" alt=""></picture> | [`ruby/stripe_bridge`](ruby/stripe_bridge) | The only code that calls Stripe |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/webhook-dark.svg"><img src="docs/images/icons/webhook-light.svg" width="20" alt=""></picture> | [`ruby/webhook_dispatcher`](ruby/webhook_dispatcher), [`ruby/mailer`](ruby/mailer) | Webhooks, emails and notifications |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/search-dark.svg"><img src="docs/images/icons/search-light.svg" width="20" alt=""></picture> | [`python`](python/packages) | Reconciliation, monitoring, load tests, the Stripe stand-in |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/browser-dark.svg"><img src="docs/images/icons/browser-light.svg" width="20" alt=""></picture> | [`web`](web) | The website, and its [design notes](web/DESIGN.md) |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/layers-dark.svg"><img src="docs/images/icons/layers-light.svg" width="20" alt=""></picture> | [`db`](db), [`proto`](proto) | Migrations, and the contracts between services |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/monitor-dark.svg"><img src="docs/images/icons/monitor-light.svg" width="20" alt=""></picture> | [`sdks`](sdks), [`integrations`](integrations/woocommerce), [`examples`](examples/shop) | Client libraries, the WooCommerce plugin, a sample shop |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/landmark-dark.svg"><img src="docs/images/icons/landmark-light.svg" width="20" alt=""></picture> | [`deploy`](deploy) | Compose, Kubernetes, [AWS](deploy/aws), and [free hosting on Oracle](deploy/oracle) |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/activity-dark.svg"><img src="docs/images/icons/activity-light.svg" width="20" alt=""></picture> | [`observability`](observability) | Dashboards, alerts, logs and traces |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/flaskconical-dark.svg"><img src="docs/images/icons/flaskconical-light.svg" width="20" alt=""></picture> | [`test`](test) | Tests across services: chaos, load, stress, recovery |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/bookopen-dark.svg"><img src="docs/images/icons/bookopen-light.svg" width="20" alt=""></picture> | [`docs`](docs) | Architecture, decisions, runbooks, measurements |
