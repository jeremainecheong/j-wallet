<p align="center">
  <img src="docs/images/hero.webp" width="100%" alt="jwallet. Big chain loyalty, for every shop. Customers pay, earn and order ahead, all in one. A green leather wallet holds a jwallet card and the cards of three shops, and a phone beside a till says: Paid $8.00, your next visit is on us.">
</p>

<p align="center">
  <a href="https://j-wallet.duckdns.org/demo"><b>Live demo</b></a> &nbsp;·&nbsp;
  <a href="#try-it"><b>Try it</b></a> &nbsp;·&nbsp;
  <a href="docs/architecture/README.md"><b>Architecture</b></a> &nbsp;·&nbsp;
  <a href="docs/features.md"><b>Features</b></a> &nbsp;·&nbsp;
  <a href="docs/scorecard.md"><b>Measurements</b></a> &nbsp;·&nbsp;
  <a href="docs/README.md"><b>All documentation</b></a>
</p>

Big chains have an app that keeps people coming back, while most small shops have a paper stamp card. **jwallet gives any shop an app like that.**
Customers use it to pay, collect stamps or cash back, and order ahead. The shop gets a till, an online store, and its money paid out to its bank.

Underneath is a full payments platform. Every cent is recorded in a double-entry ledger, and the books stay correct when an answer
gets lost, a request arrives twice, or a database server is killed in the middle of a payment.

> [!NOTE]
> This is a demonstration. Every shop and customer in it is invented, and Stripe is used in test mode only. No real money moves.

## What it does

<table>
  <tr>
    <td width="33%" valign="top"><img src="docs/images/objects/wallet.webp" width="84" alt=""><br><b>A wallet for customers</b><br>Pay by phone, by card or from a balance. Send money, split a bill, save into pots, and see where the money went.</td>
    <td width="33%" valign="top"><img src="docs/images/objects/gift.webp" width="84" alt=""><br><b>Rewards that are money</b><br>Stamp cards and cash back work with every way of paying. Each reward is a real amount in the ledger, so there are no points to convert.</td>
    <td width="33%" valign="top"><img src="docs/images/objects/bag.webp" width="84" alt=""><br><b>A till and an online store</b><br>Both share one list of products. They handle stock, orders placed ahead, tips, staff PINs and several locations.</td>
  </tr>
  <tr>
    <td valign="top"><img src="docs/images/objects/card.webp" width="84" alt=""><br><b>Many ways to sell</b><br>Subscriptions, passes, gift cards, prepaid deals, invoices, payment links, and a pay button for any website.</td>
    <td valign="top"><img src="docs/images/objects/bank.webp" width="84" alt=""><br><b>Payouts that add up</b><br>Shops are paid every day, or right away when they ask. Each payout lists the sales, refunds and fees behind it, to the cent.</td>
    <td valign="top"><img src="docs/images/objects/shield.webp" width="84" alt=""><br><b>Fraud checks and disputes</b><br>Every payment gets a risk score before any money moves. Doubtful payments wait for a person, who sees the reasons.</td>
  </tr>
</table>

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/features-dark.svg"><img src="docs/images/features-light.svg" width="100%" alt="The features of jwallet in eight groups: paying, regulars, at the counter, selling online, billing, money, for customers, and for developers and for running it. docs/features.md lists them all with links."></picture>

The [feature list](docs/features.md) describes each one and links to its code.

<p align="center"><img src="docs/images/till.webp" width="100%" alt="The till with pictures of what the shop sells and the sale being rung up, next to the same items in the shop's online store on a phone."></p>
<p align="center"><img src="docs/images/shop.webp" width="100%" alt="The shop's side: how many customers come back, and the sales report."></p>
<p align="center"><img src="docs/images/phones.webp" width="100%" alt="The customer's side on a phone: the wallet, the cards in it, spending by month and savings pots."></p>

## Try it

Open the [live demo](https://j-wallet.duckdns.org/demo) and press **Start**. In about two minutes you make a payment, send 500 payments at once, try to cheat, and
move a shop to another database while it is selling. There is nothing to install. You can also walk in as a customer, as the shop or as the back office.
The demo resets every night at 4 AM Singapore time and is closed for a few minutes while it does.

<img src="docs/images/engine.webp" width="100%" alt="The engine page after a burst of 500 payments between twelve wallets, with answers lost on purpose and the total unchanged, next to the page that replays a shop moving to another database.">

| On the live demo | What you can do there |
| --- | --- |
| [Engineering marvels](https://j-wallet.duckdns.org/engineering) | Follow one payment across a map of the system, then read how it stays correct, fast and available |
| [Engine](https://j-wallet.duckdns.org/demo/engine) | Send up to 500 payments at once, break things on purpose, and check that the total never changes |
| [Moving a shop](https://j-wallet.duckdns.org/demo/move) | Replay a real move to another database, recorded while customers were paying |
| [The sealed books](https://j-wallet.duckdns.org/books) | See the signed record of every ledger entry, which cannot be changed without anyone noticing |

The live demo is a few releases behind the code. Until its next release, these pages only work when you run `make demo` on your own computer:

| On your computer | What you can do there |
| --- | --- |
| `/demo/thief` | Steal $240 and pass it from account to account. Each transfer looks harmless, but Flink sees the pattern across all of them |
| `/demo/race` | Watch CockroachDB and our own ledger engine each record 50,000 payments, replayed at the real speed of the run |
| `/demo/region` | Pick one of three simulated regions to lose, and see what customers notice. Each one is a recorded run |
| `/demo/cells` | See what happens when one of three copies of jwallet breaks, or gets too busy, in two recorded runs |

[This table](docs/architecture/hosting.md#which-part-runs-where) lists what is on the live demo and what is not.

## Run it

You need Docker with about 8 GB of memory. An offline stand-in takes the place of Stripe, so you do not need any keys.

```sh
make demo
```

Then open **http://localhost:3000/demo** and walk in as a customer, a shop or the back office. The first start takes a few
minutes, because it plays through six months of invented business.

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
| Event shapes | http://localhost:8086 |
| Flink, with `make demo` | http://localhost:8082 |
| Grafana, with `make observe` | http://localhost:3030 |

</details>

## How it is built

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/system-dark.svg"><img src="docs/images/system-light.svg" width="100%" alt="The architecture of jwallet. Customers, shops and staff reach the Next.js website through an HTTPS proxy; a shop&#x27;s own server calls the REST API. Both end at edge_api on Rails, which keeps rate limits and sessions in Redis and calls core over gRPC. Core, in Ruby, is the only service that moves money and writes to CockroachDB. Temporal runs the long work: the orchestrator reports to core, and stripe_bridge is the only service that calls Stripe. Changefeeds publish committed changes to Kafka, whose events have fixed shapes. From there webhook_dispatcher tells shops&#x27; servers, mailer tells people, a feed fills ClickHouse for the shops&#x27; reports, and Flink looks for fraud across payments. Another process seals every entry into a signed log, and Spark and Iceberg keep all of history in a data lake. Everything is watched with OpenTelemetry, Prometheus, Loki, Tempo, Pyroscope and Grafana. On Kubernetes, Istio encrypts what services say to each other, Vault gives out database logins that last an hour, KEDA adds workers when queues grow, and Argo Rollouts releases to a few customers first."></picture>

1. People use the website and shops' servers use the REST API, both over HTTPS.
2. `edge_api` checks who is asking and applies the rate limits, then calls `core`. It stores nothing about money.
3. `core` makes the change and saves an event about it, both in one `SERIALIZABLE` transaction.
4. Work that takes seconds or even days, such as anything involving Stripe, runs as a Temporal workflow, which continues after a crash.
5. CockroachDB publishes each saved event to Kafka.
6. From Kafka, shops' servers get a signed webhook, and people get an email or a notification.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/stack-dark.svg"><img src="docs/images/stack-light.svg" width="100%" alt="What jwallet is built with, grouped into the website, services, data and events, analysis, watching it, running it, what is added on Kubernetes, and connections to others."></picture>

Four rules apply everywhere:

1. **Only `core` moves money.** No other service writes balances, ledger entries or the state of a payment.
2. **Python only reads the ledger.** Its database login has no permission to write to it.
3. **No network call inside a database transaction.** Anything that talks to Stripe runs in a workflow that can be resumed.
4. **Each guarantee has its own mechanism.** A request takes effect once, the same money is never spent twice, and the books
   balance. These are three separate mechanisms, each with its own tests.

The [architecture pages](docs/architecture/README.md) go further, and give the reason for each of the 40 decisions.

### One payment, step by step

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/payment-dark.svg"><img src="docs/images/payment-light.svg" width="100%" alt="One card payment, in order. The browser sends Pay to edge_api. edge_api asks core to approve, which saves the order as APPROVED and the attempt as PENDING in CockroachDB in one transaction. edge_api starts a Temporal workflow named after the attempt. The orchestrator asks stripe_bridge to charge, and it creates a PaymentIntent at Stripe with the attempt id as the key. The orchestrator applies the answer in core, which writes the journal, the payment, the order as COMPLETED and an outbox event in one transaction. The customer sees Paid. A changefeed then takes the event to Kafka, and from there to the shop&#x27;s server and the customer. Stripe&#x27;s webhook says the same again, and nothing changes."></picture>

[Life of a payment](docs/architecture/life-of-a-payment.md) explains each step, including what happens when Stripe does not answer.

## Follow the money

This is a $50.00 sale on its way from the customer's card to the shop's bank. Each row is one entry in the ledger, and the database refuses an entry
that does not add up to zero.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/books-dark.svg"><img src="docs/images/books-light.svg" width="100%" alt="A fifty dollar sale as six ledger entries. Each adds up to zero; the shop's bank receives 48.05 dollars."></picture>

[How the books work](docs/architecture/the-books.md) explains the accounts and the signs.

**If anyone changes an entry later, it shows, even if that is us.** Every entry also goes into a signed log that can only grow, like the public logs that browsers
use to check website certificates. A customer or a shop can check a payment on their own device without having to trust our server. The idea started with
[Stripe's post about their Ledger](https://stripe.dev/blog/ledger-stripe-system-for-tracking-and-validating-money-movement), and we added the proofs.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/sealed-dark.svg"><img src="docs/images/sealed-light.svg" width="100%" alt="The sealed log. Core commits a payment and is done. The database's changefeed tells a separate process, core-ledger-log, which adds the journal as the next leaf of a Merkle tree and signs the new root. A proof for one payment is the hashes beside its way to the root. A customer's device, a nightly check in Python and, if wanted, a public log hold it to that."></picture>

| Choice | What it does | More |
| --- | --- | --- |
| Double-entry ledger that cannot be edited | Every cent comes from one account and goes to another, so a mistake shows up | [The books](docs/architecture/the-books.md) |
| A signed log that can only grow | Even someone with full rights on the database cannot change the past without it being noticed | [0023](docs/architecture/0023-the-books-are-sealed.md) |
| `SERIALIZABLE` transactions, run again when two collide | The same money cannot be spent twice, even at the same moment | [0007](docs/architecture/0007-sequel-for-ruby-data-access.md) |
| A unique key at every step | A repeated request, event or email takes effect once | [Reliability](docs/architecture/reliability.md#nothing-happens-twice) |
| Money rules checked with TLA+ | It found a case where a payout that had been sent could also be given back to the shop. We fixed it before it ever happened | [Correctness](docs/correctness.md) |

## Is the money ever wrong?

We ask two questions. Can the design go wrong in any order of events? And does the real system go wrong while its servers are being killed?

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/proving-dark.svg"><img src="docs/images/proving-light.svg" width="100%" alt="How the money rules are checked. Proven: five kinds of TLA+ model go through every order of events in a small world, the largest 2,419,427 states, and 21 mistakes made on purpose are all found. Tested: 24 clients move money between a few wallets while database servers, copies of core, the network and clocks are broken at random; a judge replays everything in the database&#x27;s own order. 65 breakages, 5,525 confirmed, none wrong. Watched: every cent on its way belongs to an open payout, refund, hold or dispute, or an alert is raised."></picture>

[This page](docs/correctness.md) says what was proven, what was only tested, and what was neither.

## The interesting parts

### Fast when everyone pays at once

**Payments that arrive together share a transaction.** Saving each payment separately means many trips to the database. When several are waiting,
core now saves them together in one transaction, which gives 7 times as many payments a second on the same machine. A payment that arrives alone does not wait for others.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/together-dark.svg"><img src="docs/images/together-light.svg" width="100%" alt="Group commit. Before, each payment made 18 trips to the database and a commit of its own: 108 a second at most. Now whoever finds a lane free takes everybody who is waiting, and pays them all in one SERIALIZABLE transaction with 7 trips: 754 a second. A payment on its own waits for nobody. Somebody whose wallet the other lane is busy with waits for the next group. Each payment keeps a journal, an event and a key of its own."></picture>

<details>
<summary><b>Payments to a busy shop do not queue for one row: its balance is spread over 16 rows</b></summary>
<br>

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/shards-dark.svg"><img src="docs/images/shards-light.svg" width="100%" alt="Hot accounts. Before, every payment to one busy shop waited for the same balance row, so they went one at a time: 60 payments a second. Now an account that has no lower limit, such as our fees or a shop&#x27;s pending money, is spread over 16 rows; a payment adds to one of them at random, and the balance is the sum: 94 payments a second. Accounts that may not go below zero, such as a wallet, keep one row, locked while it is checked."></picture>

</details>

<details>
<summary><b>When there is too much traffic, payments go first and browsing waits</b></summary>
<br>

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/overload-dark.svg"><img src="docs/images/overload-light.svg" width="100%" alt="Overload. As requests queue at edge_api it turns away the least important first: browsing from 35 percent full, opening a checkout from 70 percent, and payments only when it is full. Those turned away get a 503 that says when to come back. Behind it, core&#x27;s 256 threads, a fifth of them kept for paying, queue for 16 database connections for at most 4 seconds, and fraud checks have 8 connections of their own. At 200 requests a second, twice as many payments are answered as before."></picture>

</details>

| Choice | What it does | Decision |
| --- | --- | --- |
| Group commit | 754 payments a second, where the first version managed 108 | [0024](docs/architecture/0024-payments-that-arrive-together-share-a-transaction.md) |
| Reports in ClickHouse | A month of a shop with 1.5 million sales opens in 80 ms instead of 244, and includes a sale made a second ago | [0032](docs/architecture/0032-reports-from-clickhouse.md) |
| Workers that follow their queues, with KEDA | In a rush more workers start, so 15,000 webhooks were delivered in 82 s instead of 119 | [0036](docs/architecture/0036-workers-follow-their-queues.md) |
| Python without its global lock | Comparing 400,000 items with Stripe's records takes 0.7 s, 2.4 times faster than on one thread | [Speed](docs/architecture/performance.md#python-without-its-global-lock) |
| Our own ledger engine, after [TigerBeetle](https://tigerbeetle.com) | An experiment that runs beside the real ledger and is compared with it to the cent. It records about 10 times as many payments a second, and confirms one only once two machines have it on disk | [0029](docs/architecture/0029-a-ledger-engine-of-our-own.md) |
| Queries tried on 20 million pretend rows | A query that would read a whole table is refused before it is merged | [`db`](db/README.md) |

### Hard to break

**We killed every part while customers were paying, and every request still got its answer.** This ran on one Kubernetes machine, with every part that fits on it switched on.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/everything-dark.svg"><img src="docs/images/everything-light.svg" width="100%" alt="Everything at once, on one Kubernetes machine with 4 processors. While customers paid, every part was killed without warning, one after another every 25 seconds: core, edge_api, Redis, Kafka, ClickHouse, the schema registry, the data lake and its storage, Flink, Temporal and its database, Vault, the watchers, a proxy, the mesh, KEDA, Argo, the workers and CockroachDB. In two runs all 7,810 requests each were answered, 97.6 and 96.1 percent of them at the first try, and none of 2,329 confirmed money moves was lost. Afterwards the ledger, the sealed log, and the data lake agreed. Cells, regions, shadow testing, the ledger engine and the copies setup were not part of it."></picture>

<details>
<summary><b>With several copies of each service, a server can die without losing a payment</b></summary>
<br>

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/copies-dark.svg"><img src="docs/images/copies-light.svg" width="100%" alt="Running several copies on Kubernetes. A load balancer spreads visitors over two to four copies of web, edge_api and core, which Kubernetes adds when their processors pass 600 millicores. edge_api finds every copy of core through a headless service and takes turns. Core knows three CockroachDB servers, each on its own machine; every row is on all three and a commit needs two, so losing one loses nothing."></picture>

</details>

<details>
<summary><b>Losing a whole region: a payment is saved in two of three regions before anyone sees "paid"</b></summary>
<br>

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/regions-dark.svg"><img src="docs/images/regions-light.svg" width="100%" alt="One CockroachDB database over three regions: Singapore, Kuala Lumpur and Jakarta, 8, 17 and 26 milliseconds apart there and back. Each has a copy of core and two database servers. Every row has five copies: two in Singapore, two in Kuala Lumpur, one in Jakarta, and a commit needs three, so it has always left the region where it was made. A load balancer sends customers to the region that leads the ledger, Singapore. If it is lost, Kuala Lumpur leads and customers go there. The regions are simulated on one machine."></picture>

</details>

<details>
<summary><b>Cells: when one copy of jwallet breaks, customers of the other copies notice nothing</b></summary>
<br>

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/cells-dark.svg"><img src="docs/images/cells-light.svg" width="100%" alt="jwallet as three cells. The caller, edge_api, holds the router itself: it reads from an id in which cell it was made, lets at most 16 calls wait for one cell, and stops asking a cell that does not answer. Each cell has its own core, its own mover and its own CockroachDB, and shares nothing. Cell A is too busy, so its mover asks cell B for room, copies a shop there and switches it over while it sells. Money from a wallet in one cell to a shop in another crosses in three steps. Nothing stands in the middle that could take all three down."></picture>

</details>

<details>
<summary><b>A very busy shop can move to its own database while it keeps selling</b></summary>
<br>

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/moving-dark.svg"><img src="docs/images/moving-light.svg" width="100%" alt="Moving a shop between two separate CockroachDB clusters while customers pay it. The mover copies the shop as it was at one moment, follows every change through a changefeed, and compares all rows. Then it switches in four steps: close the old side, let the copy hear the last changes, compare the balances, open the new side. That takes 0.33 to 0.44 seconds, and payments that arrive meanwhile wait in core. If the mover dies, a waiting payment undoes the switch after 1.5 seconds. Afterwards the changes flow the other way, so the shop can go back."></picture>

</details>

| Choice | What it does | Decision |
| --- | --- | --- |
| Outbox and changefeeds | Every saved change has its event. Shops now hear about a payment after 0.18 s, down from 16.6 s | [0002](docs/architecture/0002-outbox-via-changefeeds.md) |
| Workflows that can safely start over | After a crash in the middle of a payout, the payout is finished automatically | [0010](docs/architecture/0010-resumable-workflows-and-one-recovery-sweep.md) |
| Cells, after [AWS](https://docs.aws.amazon.com/wellarchitected/latest/reducing-scope-of-impact-with-cell-based-architecture/reducing-scope-of-impact-with-cell-based-architecture.html) and [Google's Slicer](https://www.usenix.org/conference/osdi16/technical-sessions/presentation/adya) | We broke one of three cells in three ways. All 834 payments in the other two were answered at the first try | [0037](docs/architecture/0037-cells.md) |
| Five copies of every row over three regions | No payment is lost with a region. The price is that each payment waits about 9 ms for the next region | [0035](docs/architecture/0035-losing-a-region-loses-nothing.md) |
| Moving a shop between databases, after [Stripe's design](https://stripe.dev/blog/how-stripes-document-databases-supported-99.999-uptime-with-zero-downtime-data-migrations) | 0 of 3,938 requests failed during 8 switches | [0025](docs/architecture/0025-a-shop-can-change-databases-while-it-sells.md) |

### Safe to change

**Before a release, the new version answers real requests on a private copy of the database.** If its answers differ from the running version by even one cent, the release stops and no customer ever sees it.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/shadow-dark.svg"><img src="docs/images/shadow-light.svg" width="100%" alt="Trying a new version first. Customers ask the running core, which also notes requests and answers on a tape in memory. The database is copied twice, as of one moment. The running version and the new one are then asked the same things, each on its own copy, in a network without a way out. Every answer is compared, then every table. The verdict is ready, not ready, or none, and only ready lets a release go on. All 22 mistakes that were hidden in new versions were found."></picture>

<details>
<summary><b>After that it gets 5% of the requests, and more only while it does no worse than the old version</b></summary>
<br>

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/canary-dark.svg"><img src="docs/images/canary-light.svg" width="100%" alt="A gradual release on Kubernetes. Requests from the website and from shops go through Istio&#x27;s waypoint proxy, which sends 95% to the old version and 5% to the new one. Prometheus compares the two at the same moment: failed, refused and slow calls, crashes, and whether the books still add up. Argo Rollouts asks every 15 seconds. No worse eight times in a row: the new version goes to 25%, to 50%, to everybody. Worse twice in a row: the old version, which never stopped, has everything back within seconds. Too quiet to tell for half an hour: a person decides."></picture>

</details>

| Choice | What it does | Decision |
| --- | --- | --- |
| Shadow testing, after [Diffy](https://blog.x.com/engineering/en_us/a/2015/diffy-testing-services-without-writing-tests), [Scientist](https://github.com/github/scientist) and [Stripe](https://stripe.com/blog/online-migrations) | We put 22 mistakes into new versions, one at a time, and it found all of them | [0031](docs/architecture/0031-a-new-version-must-give-the-same-answers.md) |
| Gradual releases, with Argo Rollouts | Seven versions that we broke on purpose were withdrawn automatically, and no payment was lost | [0038](docs/architecture/0038-new-versions-prove-themselves.md) |
| Features have switches | A feature can be switched off everywhere within half a second, and switches itself off when it keeps failing. What customers already bought still works | [0027](docs/architecture/0027-features-have-switches.md) |
| Events have fixed shapes, in a registry | A change that would break a reader is refused before it is merged | [0026](docs/architecture/0026-events-have-fixed-shapes.md) |

### Hard to get into

**All permissions are in one place.** 13 rules written in [Cedar](https://www.cedarpolicy.com), a language for permissions, decide 195 actions. A test fails if an endpoint does not ask them.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/policy-dark.svg"><img src="docs/images/policy-light.svg" width="100%" alt="Two questions before anything happens. May this person do this? Thirteen rules in Cedar decide 195 actions, inside the service that asks, in under a microsecond; what no rule allows is refused. Is this feature on for this shop? Every copy of core keeps the switches in memory and reads changes twice a second, so a stop arrives within half a second; a feature that keeps failing switches itself off. A switch stops what begins, never what was promised."></picture>

<details>
<summary><b>Services prove who they are: traffic is encrypted, and a service that is not on the list is refused</b></summary>
<br>

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/mesh-dark.svg"><img src="docs/images/mesh-light.svg" width="100%" alt="The service mesh on Kubernetes. Every service has a name that a certificate proves. Istio&#x27;s ztunnel, one small proxy per machine, encrypts every connection between them: Traefik to web, web to edge_api, edge_api to core, core to CockroachDB, and the same for Kafka, Redis and Temporal. Istiod gives out the certificates and the list of who may call whom. A pod that is not on the list for a service is refused, and so is a connection without a certificate. Of 1,353 connections tried, the 90 allowed ones worked and 1,263 were refused."></picture>

</details>

<details>
<summary><b>Database logins last an hour and are replaced while people pay</b></summary>
<br>

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/logins-dark.svg"><img src="docs/images/logins-light.svg" width="100%" alt="How a service gets into the database on Kubernetes. 1: Kubernetes gives each pod a token that says which service it is. 2: the pod shows it to Vault. 3: Vault asks Kubernetes whether the token is real. 4: Vault makes a user in CockroachDB for this pod alone, with the rights of the service&#x27;s role, and gives the pod its password. 5: the pod connects with it. After half an hour the pod does the same again while people pay, and after an hour CockroachDB drops the first user. An old or guessed password is refused."></picture>

</details>

| Choice | What it does | Decision |
| --- | --- | --- |
| Permissions in Cedar | An answer takes less than a microsecond and needs no network call | [0033](docs/architecture/0033-who-may-do-what-is-in-one-place.md) |
| A service mesh, on Kubernetes | We tried 1,263 forbidden connections, and none got through | [0030](docs/architecture/0030-services-prove-who-they-are.md) |
| Database logins from Vault, on Kubernetes | We killed Vault and ended every login that core had. All 948 requests still worked the first time | [0039](docs/architecture/0039-database-logins-that-expire.md) |
| Fraud across payments in Flink, after an idea of [Stripe's](https://stripe.com/gb/blog/the-ml-flywheel-how-we-continually-improve-our-models-to-reduce-card-testing) | Fraud spread over many shops or accounts is noticed about a second later. Payments do not wait for this check | [0028](docs/architecture/0028-fraud-across-payments.md) |

### All history is kept

**All of history goes into a data lake,** in [Iceberg](https://iceberg.apache.org) tables that [Spark](https://spark.apache.org) fills and queries. 174 million rows from 20 million
payments were loaded within 23 minutes. Each row was then compared with the database, with 0 differences
([0040](docs/architecture/0040-a-lake-for-all-of-history.md)).

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/lake-dark.svg"><img src="docs/images/lake-light.svg" width="100%" alt="How all of history gets into the data lake. CockroachDB writes every change into files in SeaweedFS by itself, and from time to time promises that everything up to a moment is there. Spark brings the files into Iceberg tables: only what is new up to that moment, without names or anything a person typed. The figure shows one load. Every table is filled up to the same moment, the new part of the books is added up, and only then one row in the database names a version of each table. Readers go by that row, so they see the whole load or none of it. Once a day every row is compared with the database, and files that still know somebody who left are deleted."></picture>

We also run our own dashboards, logs, traces and profiles. One trace follows a payment through every service, a separate monitor watches the money, and profiles show which code is
busy ([Observability](observability/README.md), [0034](docs/architecture/0034-we-can-see-which-code-is-busy.md)).

Read more about [speed and scale](docs/architecture/performance.md), [staying right when things break](docs/architecture/reliability.md) and [security](docs/architecture/security.md).

## Does it hold up?

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/speed-dark.svg"><img src="docs/images/speed-light.svg" width="100%" alt="The slowest 1 in 100 requests for nine everyday actions, all well inside their targets."></picture>

| We tried | What happened |
| --- | --- |
| Killing `core` with 30 requests a second going through | No customer noticed. 0 confirmed payments lost |
| Killing every part in turn with everything switched on, twice | All 7,810 requests answered each time, 97.6% and 96.1% at the first try. 0 of 2,329 confirmed money moves lost |
| Killing the only database server | Customers waited 4.5 seconds. 0 confirmed payments lost |
| Killing, freezing and cutting off servers 65 times in 10 minutes, with their clocks set wrong | 5,525 confirmed payments, transfers and refunds. 0 lost, doubled or out of order |
| Losing the leading one of three simulated regions while customers pay | No payments for 6.3 seconds, then the next region took over. 0 of 1,178 lost |
| Secretly changing old ledger entries, in 10 ways | The [signed log](docs/architecture/the-books.md) revealed every one |
| Moving a busy shop to another database, 8 times | 0 of 3,938 requests failed. The shop was closed for at most 0.44 seconds each time |
| Breaking the fast way of paying on purpose, with 200 buyers waiting | It switched itself off in 0.15 seconds. 16 buyers had to try again. All 200 paid, and none paid twice |
| Hiding 22 mistakes in a new version, one at a time | [Trying it on real requests first](docs/architecture/0031-a-new-version-must-give-the-same-answers.md) found every one before release |
| Twice the traffic one machine can carry | Payments go first. Everyone else is told to try again within 0.9 seconds |
| Random payments, refunds and lost answers against a second set of books | Both sets agree to the cent |
| 44 million payments and 202 million ledger lines | Paying takes 112 ms, inside its target. Some pages of the very largest shop miss theirs |

All of this was measured on one 4-core machine, and you can repeat it with `make`. The [scorecard](docs/scorecard.md) has every result,
including the ones that missed their target.

**What these results do not show**

- **With everything switched on, it is slower.** One machine with the mesh, Vault, Flink, ClickHouse, the lake and the dashboards serves about 20 everyday requests a second.
  The 150 a second in the scorecard, and the 754 payments a second, were measured without those extras and in another setup, so the figures cannot be compared.
- **Not everything ran together.** Cells, regions, shadow testing, the ledger engine and the setup with several copies were each tested, but never at the same time as
  the rest.
- **No real servers yet.** Nothing here was measured on a real server or on several machines. The three regions and the distances between them are simulated on one.

## Where it runs

The [live demo](https://j-wallet.duckdns.org/demo) is one server at Oracle Cloud, and costs nothing.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/oracle-dark.svg"><img src="docs/images/oracle-light.svg" width="100%" alt="The live demo on Oracle Cloud in Singapore. A browser finds the server through DuckDNS and reaches it over HTTPS and HTTP/3. Inside a virtual cloud network with one public subnet, a security list lets in ports 22, 80 and 443 only. One Ubuntu server with Docker Compose runs Caddy, which has a Let&#x27;s Encrypt certificate and sends /v1 to edge_api and everything else to web, and behind it every other service, the databases and a pretend Stripe. A laptop deploys by sending the code over SSH, and the server builds the images itself."></picture>

The same containers can run on AWS, with backups in S3, or on Kubernetes with three database servers and several copies of each service. Both have only been tested on one computer.

<details>
<summary><b>On AWS</b></summary>
<br>

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/aws-dark.svg"><img src="docs/images/aws-light.svg" width="100%" alt="jwallet on AWS. Visitors reach an Elastic IP through an internet gateway into a VPC with one public subnet, where a security group lets in ports 80 and 443. One EC2 Graviton server runs k3s, a small Kubernetes: Traefik with a Let&#x27;s Encrypt certificate, web, edge_api, core, the workers, CockroachDB, Kafka, Redis and Temporal on an encrypted EBS disk. The person who runs it connects through Systems Manager, so SSH is not open. CockroachDB backs up to a private S3 bucket every 15 minutes, and AWS Budgets sends an email before it costs too much."></picture>

</details>

[Where it runs](docs/architecture/hosting.md) compares the options, what each costs, and which parts of jwallet run there.

## Find your way around

| | Folder | What is there |
| --- | --- | --- |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/scale-dark.svg"><img src="docs/images/icons/scale-light.svg" width="20" alt=""></picture> | [`ruby/core`](ruby/core) | The ledger and every rule about money |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/lock-dark.svg"><img src="docs/images/icons/lock-light.svg" width="20" alt=""></picture> | [`ruby/edge_api`](ruby/edge_api) | REST for shops, GraphQL for the website |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/repeat-dark.svg"><img src="docs/images/icons/repeat-light.svg" width="20" alt=""></picture> | [`ruby/orchestrator`](ruby/orchestrator) | Workflows: payments, refunds, payouts, disputes, recovery |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/creditcard-dark.svg"><img src="docs/images/icons/creditcard-light.svg" width="20" alt=""></picture> | [`ruby/stripe_bridge`](ruby/stripe_bridge) | The only code that calls Stripe |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/webhook-dark.svg"><img src="docs/images/icons/webhook-light.svg" width="20" alt=""></picture> | [`ruby/webhook_dispatcher`](ruby/webhook_dispatcher), [`ruby/mailer`](ruby/mailer) | Webhooks, emails and notifications |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/search-dark.svg"><img src="docs/images/icons/search-light.svg" width="20" alt=""></picture> | [`python`](python/packages) | Reconciliation, monitoring, load tests, the Stripe stand-in, [fraud patterns in Flink](python/fraud_watch), and the [data lake](python/lake) |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/browser-dark.svg"><img src="docs/images/icons/browser-light.svg" width="20" alt=""></picture> | [`web`](web) | The website, and its [design notes](web/DESIGN.md) |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/layers-dark.svg"><img src="docs/images/icons/layers-light.svg" width="20" alt=""></picture> | [`db`](db), [`proto`](proto) | Migrations, and the contracts between services |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/monitor-dark.svg"><img src="docs/images/icons/monitor-light.svg" width="20" alt=""></picture> | [`sdks`](sdks), [`integrations`](integrations/woocommerce), [`examples`](examples/shop) | Client libraries, the WooCommerce plugin, a sample shop |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/landmark-dark.svg"><img src="docs/images/icons/landmark-light.svg" width="20" alt=""></picture> | [`deploy`](deploy) | Compose, Kubernetes, [AWS](deploy/aws), and [free hosting on Oracle](deploy/oracle) |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/activity-dark.svg"><img src="docs/images/icons/activity-light.svg" width="20" alt=""></picture> | [`observability`](observability) | Dashboards, alerts, logs, traces and profiles |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/flaskconical-dark.svg"><img src="docs/images/icons/flaskconical-light.svg" width="20" alt=""></picture> | [`test`](test), [`proofs`](proofs) | Tests across services: chaos, load, stress, recovery. The money rules in TLA+ |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/icons/bookopen-dark.svg"><img src="docs/images/icons/bookopen-light.svg" width="20" alt=""></picture> | [`docs`](docs) | Architecture, decisions, runbooks, measurements |
