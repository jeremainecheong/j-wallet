<p align="center">
  <img src="docs/images/hero.webp" width="100%" alt="jwallet. Big chain loyalty, for every shop. The till on a tablet, and a customer's wallet on a phone.">
</p>

<p align="center">
  <a href="https://j-wallet.duckdns.org/demo"><b>Live demo</b></a> &nbsp;·&nbsp;
  <a href="#run-it"><b>Run it</b></a> &nbsp;·&nbsp;
  <a href="docs/architecture/README.md"><b>Architecture</b></a> &nbsp;·&nbsp;
  <a href="docs/features.md"><b>Features</b></a> &nbsp;·&nbsp;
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

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/features-dark.svg"><img src="docs/images/features-light.svg" width="100%" alt="The features of jwallet in eight groups: paying, regulars, at the counter, selling online, billing, money, for customers, and for developers and for running it. docs/features.md lists them all with links."></picture>

[Every feature](docs/features.md), with what it does and where its code is.

<p align="center"><img src="docs/images/paying.webp" width="100%" alt="The till shows a code, the customer scans it and pays, and the stamp lands on their card."></p>
<p align="center"><img src="docs/images/shop.webp" width="100%" alt="The shop's side: how many customers come back, and the sales report."></p>
<p align="center"><img src="docs/images/phones.webp" width="100%" alt="The customer's side on a phone: the wallet, an online store, spending by month and savings pots."></p>

## How it is built

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/system-dark.svg"><img src="docs/images/system-light.svg" width="100%" alt="The architecture of jwallet. Customers, shops and staff reach the Next.js website through an HTTPS proxy; a shop&#x27;s own server calls the REST API. Both end at edge_api on Rails, which keeps rate limits and sessions in Redis and calls core over gRPC. Core, in Ruby, is the only service that moves money and writes to CockroachDB. Temporal runs the long work: the orchestrator reports to core, and stripe_bridge is the only service that calls Stripe. Changefeeds publish committed changes to Kafka, from where webhook_dispatcher tells shops&#x27; servers and mailer tells people. Two more feed ledger-log, which seals every entry into a signed log, and reports-feed, which copies the ledger into ClickHouse for the shops&#x27; reports. The database also writes every change into the storage of the data lake, where Spark and Iceberg keep all of history. Python services read the database to check the books. Prometheus, Loki, Tempo, Pyroscope and Grafana watch all of it."></picture>

1. People and shops' servers arrive over HTTPS at the website or the REST API.
2. `edge_api` decides who is asking and how often they may, then asks `core`. It holds no money state.
3. `core` writes the change and its event in one `SERIALIZABLE` transaction.
4. Work that takes seconds or days, such as anything with Stripe, is a Temporal workflow that survives a crash.
5. CockroachDB publishes each saved event to Kafka by itself.
6. Shops' servers hear about it by signed webhook, and people by email or notification.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/stack-dark.svg"><img src="docs/images/stack-light.svg" width="100%" alt="What jwallet is built with, grouped into the website, services, data and events, analysis, watching it, running it, and connections to others."></picture>

Four rules hold everywhere:

1. **Only `core` moves money.** It is the single writer of balances, journals and the state of payments.
2. **Python can look but not touch.** Its database login can read the ledger and cannot write to it.
3. **No network call inside a database transaction.** Whatever talks to Stripe runs in a workflow that can be resumed.
4. **Three guarantees, three mechanisms.** Doing a request once, never spending the same money twice, and books that
   balance each have their own mechanism and their own tests.

More in [Architecture](docs/architecture/README.md), with the reason for each of the 40 decisions.

### One payment, step by step

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/payment-dark.svg"><img src="docs/images/payment-light.svg" width="100%" alt="One card payment, in order. The browser sends Pay to edge_api. edge_api asks core to approve, which saves the order as APPROVED and the attempt as PENDING in CockroachDB in one transaction. edge_api starts a Temporal workflow named after the attempt. The orchestrator asks stripe_bridge to charge, and it creates a PaymentIntent at Stripe with the attempt id as the key. The orchestrator applies the answer in core, which writes the journal, the payment, the order as COMPLETED and an outbox event in one transaction. The customer sees Paid. A changefeed then takes the event to Kafka, and from there to the shop&#x27;s server and the customer. Stripe&#x27;s webhook says the same again, and nothing changes."></picture>

[Life of a payment](docs/architecture/life-of-a-payment.md), and what happens when Stripe does not answer.

## Where it runs

The [live demo](https://j-wallet.duckdns.org/demo) is one server at Oracle Cloud, and costs nothing.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/oracle-dark.svg"><img src="docs/images/oracle-light.svg" width="100%" alt="The live demo on Oracle Cloud in Singapore. A browser finds the server through DuckDNS and reaches it over HTTPS and HTTP/3. Inside a virtual cloud network with one public subnet, a security list lets in ports 22, 80 and 443 only. One Ubuntu server with Docker Compose runs Caddy, which has a Let&#x27;s Encrypt certificate and sends /v1 to edge_api and everything else to web, and behind it every other service, the databases and a pretend Stripe. A laptop deploys by sending the code over SSH, and the server builds the images itself."></picture>

The same containers can run on AWS, with backups in S3, or on Kubernetes with three database servers and several copies of each service.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/aws-dark.svg"><img src="docs/images/aws-light.svg" width="100%" alt="jwallet on AWS. Visitors reach an Elastic IP through an internet gateway into a VPC with one public subnet, where a security group lets in ports 80 and 443. One EC2 Graviton server runs k3s, a small Kubernetes: Traefik with a Let&#x27;s Encrypt certificate, web, edge_api, core, the workers, CockroachDB, Kafka, Redis and Temporal on an encrypted EBS disk. The person who runs it connects through Systems Manager, so SSH is not open. CockroachDB backs up to a private S3 bucket every 15 minutes, and AWS Budgets sends an email before it costs too much."></picture>

[Where it runs](docs/architecture/hosting.md) compares them all, with what each costs.

## Follow the money

A $50.00 sale, from the customer's card to the shop's bank. Each row is one entry in the ledger, and no row can be saved
unless it adds up to zero.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/books-dark.svg"><img src="docs/images/books-light.svg" width="100%" alt="A fifty dollar sale as six ledger entries. Each adds up to zero; the shop's bank receives 48.05 dollars."></picture>

[How the books work](docs/architecture/the-books.md)

**And nobody can quietly change it afterwards, not even us.** Every entry goes into a signed log that can only grow, built the way browsers
keep watch on certificates. A customer or a shop can check a payment on their own device, without believing our server. The idea started with
[Stripe's post about their Ledger](https://stripe.dev/blog/ledger-stripe-system-for-tracking-and-validating-money-movement); the proofs are ours.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/sealed-dark.svg"><img src="docs/images/sealed-light.svg" width="100%" alt="The sealed log. Core commits a payment and is done. The database's changefeed tells a separate process, core-ledger-log, which adds the journal as the next leaf of a Merkle tree and signs the new root. A proof for one payment is the hashes beside its way to the root. A customer's device, a nightly check in Python and, if wanted, a public log hold it to that."></picture>

## The interesting parts

**A busy shop is not one long queue.** Balances that everybody adds to are spread over 16 rows.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/shards-dark.svg"><img src="docs/images/shards-light.svg" width="100%" alt="Hot accounts. Before, every payment to one busy shop waited for the same balance row, so they went one at a time: 60 payments a second. Now an account that has no lower limit, such as our fees or a shop&#x27;s pending money, is spread over 16 rows; a payment adds to one of them at random, and the balance is the sum: 94 payments a second. Accounts that may not go below zero, such as a wallet, keep one row, locked while it is checked."></picture>

**Payments that arrive together share a transaction.** Whoever finds a lane free pays for everybody who is waiting.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/together-dark.svg"><img src="docs/images/together-light.svg" width="100%" alt="Group commit. Before, each payment made 18 trips to the database and a commit of its own: 108 a second at most. Now whoever finds a lane free takes everybody who is waiting, and pays them all in one SERIALIZABLE transaction with 7 trips: 754 a second. A payment on its own waits for nobody. Somebody whose wallet the other lane is busy with waits for the next group. Each payment keeps a journal, an event and a key of its own."></picture>

**When too many people come, payments go first.** Browsing waits, paying does not.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/overload-dark.svg"><img src="docs/images/overload-light.svg" width="100%" alt="Overload. As requests queue at edge_api it turns away the least important first: browsing from 35 percent full, opening a checkout from 70 percent, and payments only when it is full. Those turned away get a 503 that says when to come back. Behind it, core&#x27;s 256 threads, a fifth of them kept for paying, queue for 16 database connections for at most 4 seconds, and fraud checks have 8 connections of their own. At 200 requests a second, twice as many payments are answered as before."></picture>

**A very busy shop can get a database of its own, while it sells.** Its customers notice nothing: 0 of 3,938 requests failed during 8 switches.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/moving-dark.svg"><img src="docs/images/moving-light.svg" width="100%" alt="Moving a shop between two separate CockroachDB clusters while customers pay it. The mover copies the shop as it was at one moment, follows every change through a changefeed, and compares all rows. Then it switches in four steps: close the old side, let the copy hear the last changes, compare the balances, open the new side. That takes 0.33 to 0.44 seconds, and payments that arrive meanwhile wait in core. If the mover dies, a waiting payment undoes the switch after 1.5 seconds. Afterwards the changes flow the other way, so the shop can go back."></picture>

**With several copies, a server can die without a payment being lost.** Every row is on three database servers, and copies of each service take turns.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/copies-dark.svg"><img src="docs/images/copies-light.svg" width="100%" alt="Running several copies on Kubernetes. A load balancer spreads visitors over two to four copies of web, edge_api and core, which Kubernetes adds when their processors pass 600 millicores. edge_api finds every copy of core through a headless service and takes turns. Core knows three CockroachDB servers, each on its own machine; every row is on all three and a commit needs two, so losing one loses nothing."></picture>

**A whole region can go, too.** With the database in three, a payment is in two of them before anybody hears "paid".

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/regions-dark.svg"><img src="docs/images/regions-light.svg" width="100%" alt="One CockroachDB database over three regions: Singapore, Kuala Lumpur and Jakarta, 8, 17 and 26 milliseconds apart there and back. Each has a copy of core and two database servers. Every row has five copies: two in Singapore, two in Kuala Lumpur, one in Jakarta, and a commit needs three, so it has always left the region where it was made. A load balancer sends customers to the region that leads the ledger, Singapore. If it is lost, Kuala Lumpur leads and customers go there. The regions are simulated on one machine."></picture>

| Choice | Why | More |
| --- | --- | --- |
| Double-entry ledger that cannot be edited | Every cent has a from and a to, and a mistake shows | [The books](docs/architecture/the-books.md) |
| A signed log over the ledger that can only grow | Somebody with full rights on the database cannot change the past unseen: a customer's phone can prove it | [0023](docs/architecture/0023-the-books-are-sealed.md) |
| `SERIALIZABLE`, with whole transactions run again | The same money cannot be spent twice, even at the same moment | [0007](docs/architecture/0007-sequel-for-ruby-data-access.md) |
| A key at every hop | A repeated request, event or email has one effect | [Reliability](docs/architecture/reliability.md#nothing-happens-twice) |
| Payments that arrive together share a transaction | 7 times as many payments a second from the same machine: 754 where the first version took 108 | [0024](docs/architecture/0024-payments-that-arrive-together-share-a-transaction.md) |
| Outbox and changefeeds | No saved change without its event. Shops hear in 0.18 s where it was 16.6 s | [0002](docs/architecture/0002-outbox-via-changefeeds.md) |
| Workflows that start again from the top | A crash in the middle of a payout is finished, not investigated | [0010](docs/architecture/0010-resumable-workflows-and-one-recovery-sweep.md) |
| Releases one service at a time | 1 of 13,931 requests had to be sent again during two releases | [Reliability](docs/architecture/reliability.md#releases-nobody-notices) |
| Reports added up in ClickHouse, with the last seconds from the ledger | A month of a shop with 1.5 million sales opens in 80 ms where it took 244, with the sale of a second ago in it. Stored days answer when ClickHouse cannot | [0031](docs/architecture/0032-reports-from-clickhouse.md) |
| All of history in a data lake: [Iceberg](https://iceberg.apache.org) tables that [Spark](https://spark.apache.org) fills and asks | 174 million rows from 20 million payments brought in within 23 minutes, then each compared with the database: 0 differences. Paying stays at 38 ms meanwhile, 36 without | [0040](docs/architecture/0040-a-lake-for-all-of-history.md) |
| A shop moves to another database cluster while it takes payments, after [Stripe's design](https://stripe.dev/blog/how-stripes-document-databases-supported-99.999-uptime-with-zero-downtime-data-migrations) | A very busy shop can have its own database, and nobody sees the move | [0025](docs/architecture/0025-a-shop-can-change-databases-while-it-sells.md) |
| Cells: complete copies that share nothing, after [AWS](https://docs.aws.amazon.com/wellarchitected/latest/reducing-scope-of-impact-with-cell-based-architecture/reducing-scope-of-impact-with-cell-based-architecture.html), and shops that leave a busy one by themselves, after [Google's Slicer](https://www.usenix.org/conference/osdi16/technical-sessions/presentation/adya) | One of three was broken in three ways, and all 834 payments in the other two got their answer at the first try | [0037](docs/architecture/0037-cells.md) |
| Features have switches, for one shop or for all | A feature that misbehaves is off everywhere within half a second, by hand or by itself, and what customers hold still works | [0027](docs/architecture/0027-features-have-switches.md) |
| Flink reads every card payment and transfer from Kafka, after an idea of [Stripe's](https://stripe.com/gb/blog/the-ml-flywheel-how-we-continually-improve-our-models-to-reduce-card-testing) | Fraud spread over many shops or accounts is seen a second later. No payment waits for it | [0028](docs/architecture/0028-fraud-across-payments.md) |
| A service mesh, on Kubernetes | What services say to each other is encrypted, and a service that was broken into cannot reach the database. 1,263 forbidden connections tried, none got through | [0030](docs/architecture/0030-services-prove-who-they-are.md) |
| Database logins that expire, on Kubernetes | Every copy of a service has a password of its own for an hour, and changes it while people pay. Vault killed and every login of core ended: 948 requests, all worked the first time | [0039](docs/architecture/0039-database-logins-that-expire.md) |
| Five copies of every row over three regions | Losing a whole region loses no payment. It costs each payment one trip to the next region, about 9 ms | [0035](docs/architecture/0035-losing-a-region-loses-nothing.md) |
| Python without its global lock | Comparing 400,000 items with Stripe takes 0.7 s, 2.4 times faster than on one thread | [Speed](docs/architecture/performance.md#python-without-its-global-lock) |
| Money rules checked in every order of events, with TLA+ | It found a payout that could have been given back although it was sent, before that ever happened | [Correctness](docs/correctness.md) |
| A ledger engine of our own, beside the real one, after [TigerBeetle](https://tigerbeetle.com) | It records about 10 times as many payments a second as the ledger in the database, confirms only what two machines have on disk, is compared with it to the cent, and has to survive 200,400 made-up worlds full of disasters | [0029](docs/architecture/0029-a-ledger-engine-of-our-own.md) |
| A new version answers real requests on a private copy first, after [Diffy](https://blog.x.com/engineering/en_us/a/2015/diffy-testing-services-without-writing-tests), [Scientist](https://github.com/github/scientist) and [Stripe](https://stripe.com/blog/online-migrations) | One cent of difference from the running version, and the release stops before anybody meets it | [0031](docs/architecture/0031-a-new-version-must-give-the-same-answers.md) |
| A new version gets 5% of the requests first | It goes away by itself when it is worse than the old one beside it. Seven versions broken on purpose were stopped with no payment lost | [0038](docs/architecture/0038-new-versions-prove-themselves.md) |
| Who may do what in one place, in [Cedar](https://www.cedarpolicy.com) | 13 rules decide 195 actions, and no endpoint can forget to ask. An answer takes less than a microsecond and no network call | [0033](docs/architecture/0033-who-may-do-what-is-in-one-place.md) |
| Queries tested against 20 million pretend rows | One that would read a whole table is refused before it is merged | [`db`](db/README.md) |
| Self-hosted dashboards, logs, traces and profiles | A payment is one trace, money has a watcher of its own, and we see which code is busy | [Observability](observability/README.md) |

[Speed and scale](docs/architecture/performance.md) · [Staying right when things break](docs/architecture/reliability.md) · [Security](docs/architecture/security.md)

## Is the money ever wrong?

Two questions: can the design go wrong in any order of events, and does the real system go wrong while its servers are being killed?

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/proving-dark.svg"><img src="docs/images/proving-light.svg" width="100%" alt="How the money rules are checked. Proven: five kinds of TLA+ model go through every order of events in a small world, the largest 2,419,427 states, and 21 mistakes made on purpose are all found. Tested: 24 clients move money between a few wallets while database servers, copies of core, the network and clocks are broken at random; a judge replays everything in the database&#x27;s own order. 65 breakages, 5,525 confirmed, none wrong. Watched: every cent on its way belongs to an open payout, refund, hold or dispute, or an alert is raised."></picture>

[Is the money ever wrong?](docs/correctness.md) says what was proven, what was only tested, and what was neither.

## Does it hold up?

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/speed-dark.svg"><img src="docs/images/speed-light.svg" width="100%" alt="The slowest 1 in 100 requests for nine everyday actions, all well inside their targets."></picture>

| We tried | What happened |
| --- | --- |
| Killing `core` with 30 requests a second going through | Nobody noticed. 0 confirmed payments lost |
| Killing the only database server | 4.5 seconds of waiting. 0 confirmed payments lost |
| Killing, freezing and cutting off servers 65 times in 10 minutes, with their clocks set wrong | 5,525 confirmed payments, transfers and refunds. 0 lost, doubled or out of order |
| Losing the leading one of three simulated regions while customers pay | 6.3 seconds without a payment, then the next region goes on. 0 of 1,178 lost |
| Changing the books behind their back, in 10 ways | The [sealed log](docs/architecture/the-books.md) showed every one |
| Moving a busy shop to another database, 8 times | 0 of 3,938 requests failed. Closed for at most 0.44 seconds |
| Breaking the fast way of paying on purpose, with 200 buyers waiting | It switched itself off in 0.15 seconds. 16 had to try again, all 200 paid, none twice |
| Hiding 22 mistakes in a new version, one at a time | [Trying it on real requests first](docs/architecture/0031-a-new-version-must-give-the-same-answers.md) found every one before release |
| Twice the traffic one machine can carry | Payments go first. Others hear "try again" within 0.9 seconds |
| Random payments, refunds and lost answers against a second set of books | The two agree to the cent |
| 44 million payments and 202 million ledger lines | Paying takes 112 ms, inside its target. Some pages of the very largest shop miss theirs |

These are measurements from one 4-core machine, repeatable with `make`. The [scorecard](docs/scorecard.md) has all of them,
including what missed its target and what is not proven yet.

## Run it

To look around without installing anything, open the [live demo](https://j-wallet.duckdns.org/demo) and press **Start**:
pay once, pay 500 times at once, try to cheat, and move the shop while it sells. It takes two minutes. Or walk in as a customer, the shop or the back office. It starts afresh every night at 4 AM Singapore time and is closed for a few minutes then.

Behind the counter there is more to try:

| Page | What you can do there |
| --- | --- |
| [Engineering marvels](https://j-wallet.duckdns.org/engineering) | Send one payment across the map of the system, then read what keeps it right, fast and open, each with its measured result |
| [Follow the stolen money](https://j-wallet.duckdns.org/demo/thief) | Steal $240 and pass it on. Each transfer looks harmless, and Flink notices that together they are not |
| [Race two ledgers](https://j-wallet.duckdns.org/demo/race) | 50,000 payments written down by CockroachDB and by our own ledger, a recorded run at its real speed |
| [Lose a whole region](https://j-wallet.duckdns.org/demo/region) | Pick one of three simulated regions and see what customers notice, a recorded run for each |
| [Engine](https://j-wallet.duckdns.org/demo/engine) | Fire up to 500 payments at once, break things on purpose, and watch the total hold |
| [Moving a shop](https://j-wallet.duckdns.org/demo/move) | Watch a real move to another database, recorded while customers were paying |
| [The sealed books](https://j-wallet.duckdns.org/books) | See the signed record that nobody can change afterwards |

<img src="docs/images/engine.webp" width="100%" alt="The engine page after a burst of 500 payments between twelve wallets, with answers lost on purpose and the total unchanged, next to the page that replays a shop moving to another database.">

You need Docker with about 8 GB of memory. Stripe is replaced by an offline stand-in, so there are no keys to get.

```sh
make demo
```

Then open **http://localhost:3000/demo** and walk in as a customer, a shop or the back office. The first start takes a few
minutes, because it lives through six months of invented business.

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
