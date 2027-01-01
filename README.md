<p align="center">
  <img src="docs/images/hero.webp" width="100%" alt="jwallet. Big chain loyalty, for every shop. Customers pay, earn and order ahead, all in one. A green leather wallet holds a jwallet card and the cards of three shops, and a phone beside a till says: Paid $8.00, your next visit is on us.">
</p>

<p align="center">
  <a href="https://j-wallet.duckdns.org/demo"><b>Live demo</b></a> &nbsp;·&nbsp;
  <a href="#what-shops-and-customers-get"><b>What it does</b></a> &nbsp;·&nbsp;
  <a href="#how-it-works"><b>How it works</b></a> &nbsp;·&nbsp;
  <a href="#what-we-built-it-to-withstand"><b>What it withstands</b></a> &nbsp;·&nbsp;
  <a href="#whose-ideas-these-are"><b>Credits</b></a> &nbsp;·&nbsp;
  <a href="#run-it"><b>Run it</b></a> &nbsp;·&nbsp;
  <a href="docs/README.md"><b>Docs</b></a>
</p>

Big chains have an app that keeps people coming back, while most small shops have a paper stamp card. **jwallet gives any shop an app like that.**
Customers use it to pay, collect stamps or cash back, and order ahead. The shop gets a till, an online store, and its money paid out to its bank.

Underneath is a full payments platform. Every cent is recorded in a double-entry ledger, and the books stay correct when an answer
gets lost, a request arrives twice, or a database server is killed in the middle of a payment.

> [!NOTE]
> This is a demonstration. Every shop and customer in it is invented, and Stripe is used in test mode only. No real money moves.

## What shops and customers get

<table>
  <tr>
    <td width="50%" valign="top"><img src="docs/images/objects/wallet.webp" width="84" alt=""><br><b>A wallet for customers</b><br>Pay by phone, by card or from a balance. Send money, split a bill, save into pots, and see where the money went.</td>
    <td width="50%" valign="top"><img src="docs/images/objects/gift.webp" width="84" alt=""><br><b>Rewards that are money</b><br>Stamp cards and cash back work with every way of paying. Each reward is a real amount in the ledger, so there are no points to convert.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><img src="docs/images/objects/bag.webp" width="84" alt=""><br><b>A till and an online store</b><br>Both share one list of products. They handle stock, orders placed ahead, tips, staff PINs and several locations.</td>
    <td width="50%" valign="top"><img src="docs/images/objects/card.webp" width="84" alt=""><br><b>Many ways to sell</b><br>Subscriptions, passes, gift cards, prepaid deals, invoices, payment links, and a pay button for any website.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><img src="docs/images/objects/bank.webp" width="84" alt=""><br><b>Payouts that add up</b><br>Shops are paid every day, or right away when they ask. Each payout lists the sales, refunds and fees behind it, to the cent.</td>
    <td width="50%" valign="top"><img src="docs/images/objects/shield.webp" width="84" alt=""><br><b>Fraud checks and disputes</b><br>Every payment gets a risk score before any money moves. Doubtful payments wait for a person, who sees the reasons.</td>
  </tr>
</table>

<p align="center"><img src="docs/images/till.webp" width="100%" alt="The till with pictures of what the shop sells and the sale being rung up, next to the same items in the shop's online store on a phone."></p>
<p align="center"><img src="docs/images/shop.webp" width="49%" alt="The shop's side: how many customers come back, and the sales report."> <img src="docs/images/phones.webp" width="49%" alt="The customer's side on a phone: the wallet, the cards in it, spending by month and savings pots."></p>

The [feature list](docs/features.md) has everything, with links to the code.

## Try the live demo

Open the [demo](https://j-wallet.duckdns.org/demo) and press **Start**. In about two minutes you make a payment, send 500 payments at once, try to cheat, and
move a shop to another database while it is selling. You can also walk in as a customer, as the shop or as the back office.

<img src="docs/images/engine.webp" width="100%" alt="The engine page after a burst of 500 payments between twelve wallets, with answers lost on purpose and the total unchanged, next to the page that replays a shop moving to another database.">

| Page | What you can do there |
| --- | --- |
| [Engineering marvels](https://j-wallet.duckdns.org/engineering) | Follow one payment across a map of the system |
| [Engine](https://j-wallet.duckdns.org/demo/engine) | Send up to 500 payments at once, break things on purpose, and check that the total never changes |
| [Moving a shop](https://j-wallet.duckdns.org/demo/move) | Replay a real move to another database, recorded while customers were paying |
| [The sealed books](https://j-wallet.duckdns.org/books) | See the signed record of every ledger entry |

The demo resets every night at 4 AM Singapore time and is closed for a few minutes while it does.

<details>
<summary><b>Four more pages that only work on your own computer for now</b></summary>
<br>

The live demo is a few releases behind the code. Until its next release, start these with [`make demo`](#run-it).

| On your computer | What you can do there |
| --- | --- |
| `/demo/thief` | Steal $240 and pass it from account to account. Each transfer looks harmless, but Flink sees the pattern across all of them |
| `/demo/race` | Watch CockroachDB and our own ledger engine each record 50,000 payments, replayed at the real speed of the run |
| `/demo/region` | Pick one of three simulated regions to lose, and see what customers notice. Each one is a recorded run |
| `/demo/cells` | See what happens when one of three copies of jwallet breaks, or gets too busy, in two recorded runs |

[This table](docs/architecture/hosting.md#which-part-runs-where) lists what is on the live demo and what is not.

</details>

## How it works

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/system-dark.svg"><img src="docs/images/system-light.svg" width="100%" alt="The architecture of jwallet. Customers, shops and staff reach the Next.js website through an HTTPS proxy; a shop&#x27;s own server calls the REST API. Both end at edge_api on Rails, which keeps rate limits and sessions in Redis and calls core over gRPC. Core, in Ruby, is the only service that moves money and writes to CockroachDB. Temporal runs the long work: the orchestrator reports to core, and stripe_bridge is the only service that calls Stripe. Changefeeds publish committed changes to Kafka, whose events have fixed shapes. From there webhook_dispatcher tells shops&#x27; servers, mailer tells people, a feed fills ClickHouse for the shops&#x27; reports, and Flink looks for fraud across payments. Another process seals every entry into a signed log, and Spark and Iceberg keep all of history in a data lake. Everything is watched with OpenTelemetry, Prometheus, Loki, Tempo, Pyroscope and Grafana. On Kubernetes, Istio encrypts what services say to each other, Vault gives out database logins that last an hour, KEDA adds workers when queues grow, and Argo Rollouts releases to a few customers first."></picture>

1. People use the website and shops' servers use the REST API, both over HTTPS.
2. `edge_api` checks who is asking and applies the rate limits, then calls `core`. It stores nothing about money.
3. `core` makes the change and saves an event about it, both in one `SERIALIZABLE` transaction.
4. Work that takes seconds or even days, such as anything involving Stripe, runs as a Temporal workflow, which continues after a crash.
5. CockroachDB publishes each saved event to Kafka.
6. From Kafka, shops' servers get a signed webhook, and people get an email or a notification.

Four rules apply everywhere:

1. **Only `core` moves money.** No other service writes balances, ledger entries or the state of a payment.
2. **Python only reads the ledger.** Its database login has no permission to write to it.
3. **No network call inside a database transaction.** Anything that talks to Stripe runs in a workflow that can be resumed.
4. **Each guarantee has its own mechanism.** A request takes effect once, the same money is never spent twice, and the books
   balance. These are three separate mechanisms, each with its own tests.

### What it is built with

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/stack-dark.svg"><img src="docs/images/stack-light.svg" width="100%" alt="What jwallet is built with, grouped into the website, services, data and events, analysis, watching it, running it, what is added on Kubernetes, and connections to others."></picture>

### Where the money goes

This is a $50.00 sale on its way from the customer's card to the shop's bank. Each row is one entry in the ledger, and the database refuses an entry
that does not add up to zero.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/books-dark.svg"><img src="docs/images/books-light.svg" width="100%" alt="A fifty dollar sale as six ledger entries. Each adds up to zero; the shop's bank receives 48.05 dollars."></picture>

**Read more:** [Architecture and the 40 decisions](docs/architecture/README.md) · [Life of a payment](docs/architecture/life-of-a-payment.md) · [How the books work](docs/architecture/the-books.md)

## What we built it to withstand

### 1. Mistakes with money

We ask two questions. Can the design go wrong in any order of events? And does the real system go wrong while its servers are being killed?

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/proving-dark.svg"><img src="docs/images/proving-light.svg" width="100%" alt="How the money rules are checked. Proven: five kinds of TLA+ model go through every order of events in a small world, the largest 2,419,427 states, and 21 mistakes made on purpose are all found. Tested: 24 clients move money between a few wallets while database servers, copies of core, the network and clocks are broken at random; a judge replays everything in the database&#x27;s own order. 65 breakages, 5,525 confirmed, none wrong. Watched: every cent on its way belongs to an open payout, refund, hold or dispute, or an alert is raised."></picture>

- **Nothing happens twice.** Every step has a unique key, and `SERIALIZABLE` transactions stop the same money from being spent twice, even at the same moment.
- **The past cannot be changed in secret.** Every entry also goes into a signed log that can only grow. We secretly changed old entries in 10 ways, and the log revealed every one.
  The idea started with [Stripe's post about their Ledger](https://stripe.dev/blog/ledger-stripe-system-for-tracking-and-validating-money-movement).
- **Checking the design paid off.** It found a case where a payout that had been sent could also be given back to the shop. We fixed it before it ever happened.

**Read more:** [What was proven, and what was only tested](docs/correctness.md) · [The signed log](docs/architecture/the-books.md#the-signed-log)

### 2. Everyone paying at once

Saving each payment separately means many trips to the database. When several are waiting, core saves them together in one transaction, which gives
7 times as many payments a second on the same machine. A payment that arrives alone does not wait for others.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/together-dark.svg"><img src="docs/images/together-light.svg" width="100%" alt="Group commit. Before, each payment made 18 trips to the database and a commit of its own: 108 a second at most. Now whoever finds a lane free takes everybody who is waiting, and pays them all in one SERIALIZABLE transaction with 7 trips: 754 a second. A payment on its own waits for nobody. Somebody whose wallet the other lane is busy with waits for the next group. Each payment keeps a journal, an event and a key of its own."></picture>

- **Payments go first.** At twice the traffic one machine can carry, browsing is told to try again within 0.9 seconds, and payments still go through.
- **Reports stay quick.** A month of a shop with 1.5 million sales opens in 80 ms from ClickHouse, and includes a sale made a second ago.
- **Years of history fit.** With 44 million payments in the books, paying takes 112 ms. All of history also goes into a [data lake](docs/architecture/0040-a-lake-for-all-of-history.md) that Spark can query.
- **We also built our own ledger engine,** after [TigerBeetle](https://tigerbeetle.com). This experiment runs beside the real ledger and records about 10 times as many payments a second.

**Read more:** [Speed and scale](docs/architecture/performance.md) · [The ledger engine](docs/architecture/0029-a-ledger-engine-of-our-own.md)

### 3. Parts that fail

We killed every part while customers were paying, and every request still got its answer. This ran on one Kubernetes machine, with every part that fits on it switched on.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/everything-dark.svg"><img src="docs/images/everything-light.svg" width="100%" alt="Everything at once, on one Kubernetes machine with 4 processors. While customers paid, every part was killed without warning, one after another every 25 seconds: core, edge_api, Redis, Kafka, ClickHouse, the schema registry, the data lake and its storage, Flink, Temporal and its database, Vault, the watchers, a proxy, the mesh, KEDA, Argo, the workers and CockroachDB. In two runs all 7,810 requests each were answered, 97.6 and 96.1 percent of them at the first try, and none of 2,329 confirmed money moves was lost. Afterwards the ledger, the sealed log, and the data lake agreed. Cells, regions, shadow testing, the ledger engine and the copies setup were not part of it."></picture>

- **A whole region can go.** When we lost the leading one of three simulated regions, payments stopped for 6.3 seconds and then the next region took over. None of 1,178 was lost.
- **One copy can break alone.** We broke one of three separate copies of jwallet, called cells. All 834 payments in the other two were answered at the first try.
- **A busy shop can move while it sells.** It changes to another database, after [Stripe's design](https://stripe.dev/blog/how-stripes-document-databases-supported-99.999-uptime-with-zero-downtime-data-migrations).
  0 of 3,938 requests failed during 8 switches.

**Read more:** [Staying right when things break](docs/architecture/reliability.md)

### 4. New versions that are wrong

Before a release, the new version answers real requests on a private copy of the database. If its answers differ from the running version by even one cent, the release stops and no customer ever sees it.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/shadow-dark.svg"><img src="docs/images/shadow-light.svg" width="100%" alt="Trying a new version first. Customers ask the running core, which also notes requests and answers on a tape in memory. The database is copied twice, as of one moment. The running version and the new one are then asked the same things, each on its own copy, in a network without a way out. Every answer is compared, then every table. The verdict is ready, not ready, or none, and only ready lets a release go on. All 22 mistakes that were hidden in new versions were found."></picture>

- **It finds mistakes.** We hid 22 in new versions, one at a time, and it found all of them. The idea comes from [Diffy](https://blog.x.com/engineering/en_us/a/2015/diffy-testing-services-without-writing-tests), [Scientist](https://github.com/github/scientist) and [Stripe](https://stripe.com/blog/online-migrations).
- **Then a few customers go first.** The new version gets 5% of the requests, and more only while it does no worse than the old one.
- **Features have switches.** A feature can be switched off everywhere within half a second, and switches itself off when it keeps failing.

**Read more:** [How releases work](docs/architecture/reliability.md#releases-nobody-notices)

### 5. People who should not get in

All permissions are in one place. 13 rules written in [Cedar](https://www.cedarpolicy.com), a language for permissions, decide 195 actions. A test fails if an endpoint does not ask them.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/policy-dark.svg"><img src="docs/images/policy-light.svg" width="100%" alt="Two questions before anything happens. May this person do this? Thirteen rules in Cedar decide 195 actions, inside the service that asks, in under a microsecond; what no rule allows is refused. Is this feature on for this shop? Every copy of core keeps the switches in memory and reads changes twice a second, so a stop arrives within half a second; a feature that keeps failing switches itself off. A switch stops what begins, never what was promised."></picture>

- **Services prove who they are.** On Kubernetes, traffic between them is encrypted. We tried 1,263 forbidden connections, and none got through.
- **Database logins last an hour.** Vault hands them out, and they are replaced while people pay.
- **Fraud is checked twice.** Every payment gets a score before any money moves. Flink also looks for patterns across all payments, after an idea of
  [Stripe's](https://stripe.com/gb/blog/the-ml-flywheel-how-we-continually-improve-our-models-to-reduce-card-testing).

**Read more:** [Security](docs/architecture/security.md)

## Whose ideas these are

Most of the good ideas here were published by someone else first. We wrote our own small versions from what they published, and these gave us the most:

| Idea | From |
| --- | --- |
| A key on every request, so nobody is charged twice | Stripe: [Ben Smith](https://stripe.dev/blog/because-nobody-likes-being-charged-twice) and [Brandur Leach](https://stripe.com/blog/idempotency) |
| A ledger that shows when money is missing | Stripe: [Ilya Ganelin](https://stripe.dev/blog/ledger-stripe-system-for-tracking-and-validating-money-movement) |
| Moving a shop to another database while it sells | Stripe: [Jimmy Morzaria and Suraj Narkhede](https://stripe.dev/blog/how-stripes-document-databases-supported-99.999-uptime-with-zero-downtime-data-migrations) |
| Payments go first when it is busy | Stripe: [Paul Tarjan](https://stripe.com/blog/rate-limiters) |
| Comparing a new version with the old one on real requests | Stripe: [Jacqueline Xu](https://stripe.com/blog/online-migrations), [Twitter's Diffy](https://blog.x.com/engineering/en_us/a/2015/diffy-testing-services-without-writing-tests), [GitHub's Scientist](https://github.com/github/scientist) |
| Looking for fraud across all shops | Stripe: [Ryan Drapeau and Inayat Khosla](https://stripe.com/gb/blog/the-ml-flywheel-how-we-continually-improve-our-models-to-reduce-card-testing) |
| Whoever is free does the work of everyone waiting | [Flat combining](https://people.csail.mit.edu/shanir/publications/Flat%20Combining%20SPAA%2010.pdf), by Danny Hendler, Itai Incze, Nir Shavit and Moran Tzafrir |
| Checking a design in every state, and breaking the real system | [TLA+](https://lamport.azurewebsites.net/tla/tla.html), by Leslie Lamport, and [Jepsen](https://jepsen.io), by Kyle Kingsbury |
| A signed log that can only grow | [Certificate Transparency](https://www.rfc-editor.org/rfc/rfc9162.html), by Ben Laurie, Eran Messeri and Rob Stradling |
| Separate copies, so one can break alone | [AWS](https://docs.aws.amazon.com/wellarchitected/latest/reducing-scope-of-impact-with-cell-based-architecture/reducing-scope-of-impact-with-cell-based-architecture.html), [Slack](https://slack.engineering/slacks-migration-to-a-cellular-architecture/) and [Google's Slicer](https://www.usenix.org/conference/osdi16/technical-sessions/presentation/adya) |
| A ledger engine tested in simulated worlds | [TigerBeetle](https://docs.tigerbeetle.com/about/architecture) and [FoundationDB](https://apple.github.io/foundationdb/testing.html) |

The [full list](docs/credits.md) has every source, what we took from it and what we do differently.

## How fast it is, and what we have not shown

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/speed-dark.svg"><img src="docs/images/speed-light.svg" width="100%" alt="The slowest 1 in 100 requests for nine everyday actions, all well inside their targets."></picture>

This was measured on one 4-core machine, and you can repeat it with `make`. The [scorecard](docs/scorecard.md) has every result, including the ones that missed their target.

- **With everything switched on, it is slower.** One machine with the mesh, Vault, Flink, ClickHouse, the lake and the dashboards serves about 20 everyday requests a second.
  The 150 a second in the scorecard, and the 754 payments a second, were measured without those extras and in another setup, so the figures cannot be compared.
- **Not everything ran together.** Cells, regions, shadow testing, the ledger engine and the setup with several copies were each tested, but never at the same time as
  the rest.
- **No real servers yet.** Nothing here was measured on a real server or on several machines. The three regions and the distances between them are simulated on one.

## Run it

You need Docker with about 8 GB of memory. An offline stand-in takes the place of Stripe, so you do not need any keys.

```sh
make demo
```

Then open **http://localhost:3000/demo** and walk in as a customer, a shop or the back office. The first start takes a few
minutes, because it plays through six months of invented business.

<details>
<summary><b>Other ways to run it</b></summary>
<br>

| To | Run |
| --- | --- |
| Start with an empty platform | `make stack` |
| Add dashboards, alerts, logs, traces and profiles | `make observe` |
| Add fraud patterns across payments, in Flink | `make stack FRAUD_WATCH=1` |
| Add the data lake, with all of history for Spark to ask | `make lake`, beside a running stack or demo |
| Use the Stripe sandbox (keys in `.env`, see `.env.example`) | `make stack STRIPE=sandbox` |
| Run on a local Kubernetes cluster | `make kind` |
| Start only the databases, to work on one service | `make up migrate seed` |
| Run every test suite | `make test` |
| Stop, and keep the data | `make stack-down` |

</details>

<details>
<summary><b>Addresses once it runs</b></summary>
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

The [live demo](https://j-wallet.duckdns.org/demo) is one server at Oracle Cloud, and costs nothing. The same containers can run on AWS or on Kubernetes, which have only been tested on one computer.
[Where it runs](docs/architecture/hosting.md) compares them, with diagrams and costs.

## Find your way around the code

| Folder | What is there |
| --- | --- |
| [`ruby/core`](ruby/core) | The ledger and every rule about money |
| [`ruby/edge_api`](ruby/edge_api) | REST for shops, GraphQL for the website |
| [`ruby/orchestrator`](ruby/orchestrator) | Workflows: payments, refunds, payouts, disputes, recovery |
| [`ruby/stripe_bridge`](ruby/stripe_bridge) | The only code that calls Stripe |
| [`ruby/webhook_dispatcher`](ruby/webhook_dispatcher), [`ruby/mailer`](ruby/mailer) | Webhooks, emails and notifications |
| [`python`](python/packages) | Reconciliation, monitoring, load tests, the Stripe stand-in, [fraud patterns in Flink](python/fraud_watch), and the [data lake](python/lake) |
| [`web`](web) | The website, and its [design notes](web/DESIGN.md) |
| [`db`](db), [`proto`](proto) | Migrations, and the contracts between services |
| [`sdks`](sdks), [`integrations`](integrations/woocommerce), [`examples`](examples/shop) | Client libraries, the WooCommerce plugin, a sample shop |
| [`deploy`](deploy) | Compose, Kubernetes, [AWS](deploy/aws), and [free hosting on Oracle](deploy/oracle) |
| [`observability`](observability) | Dashboards, alerts, logs, traces and profiles |
| [`test`](test), [`proofs`](proofs) | Tests across services: chaos, load, stress, recovery. The money rules in TLA+ |
| [`docs`](docs) | Architecture, decisions, runbooks, measurements |
