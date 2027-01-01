# Whose ideas these are

Most of the good ideas in jwallet were published by someone else first. This page says who, and what we did with each one. Everything here is our own small version, written from
what they published. None of these people or companies has anything to do with jwallet.

## From Stripe

| Source | What we took from it | What is different here |
| --- | --- | --- |
| [Because nobody likes being charged twice](https://stripe.dev/blog/because-nobody-likes-being-charged-twice), Ben Smith, 2025<br>[Designing robust and predictable APIs with idempotency](https://stripe.com/blog/idempotency), Brandur Leach, 2017 | Every request that moves money carries a key, so it can safely be sent again | The key is saved in the same transaction as the money, and the promise is checked by a model and on the real system ([Correctness](correctness.md#what-came-from-stripe)) |
| [Ledger: Stripe's system for tracking and validating money movement](https://stripe.dev/blog/ledger-stripe-system-for-tracking-and-validating-money-movement), Ilya Ganelin, 2024 | A ledger that is never edited, and accounts that must empty again, so that missing money shows up | We added a signed log, so that anyone can check that the past was not changed ([0023](architecture/0023-the-books-are-sealed.md)) |
| [How Stripe's document databases supported 99.999% uptime with zero-downtime data migrations](https://stripe.dev/blog/how-stripes-document-databases-supported-99.999-uptime-with-zero-downtime-data-migrations), Jimmy Morzaria and Suraj Narkhede, 2024 | The plan for moving a shop to another database: copy, follow the changes, compare, switch, and be able to go back | Payments wait during the switch instead of failing, and the ledger has to balance on both sides ([0025](architecture/0025-a-shop-can-change-databases-while-it-sells.md)) |
| [Online migrations at scale](https://stripe.com/blog/online-migrations), Jacqueline Xu, 2017 | Compare the old and the new way on real requests, and switch only when everything matches | We do it for calls that move money, on a private copy of the database ([0031](architecture/0031-a-new-version-must-give-the-same-answers.md)) |
| [Scaling your API with rate limiters](https://stripe.com/blog/rate-limiters), Paul Tarjan, 2017 | Keep part of the capacity for the most important requests, and have switches for when something automatic goes wrong | Theirs watches a whole fleet of servers. Ours looks at one process ([Speed](architecture/performance.md#overload-payments-go-first), [0027](architecture/0027-features-have-switches.md)) |
| [The ML flywheel: How we continually improve our models to reduce card testing](https://stripe.com/gb/blog/the-ml-flywheel-how-we-continually-improve-our-models-to-reduce-card-testing), Ryan Drapeau and Inayat Khosla, 2024 | Look for fraud across all shops, and end a control when the attack is over | They use trained models. We use rules that can be explained ([0028](architecture/0028-fraud-across-payments.md)) |
| [Fast and flexible observability with canonical log lines](https://stripe.com/blog/canonical-log-lines), 2019 | One log line that sums up a whole piece of work | We use it for each burst on the [engine page](https://j-wallet.duckdns.org/demo/engine) |

## Correct money

| Source | What we took from it | Where |
| --- | --- | --- |
| Double-entry bookkeeping, which [Luca Pacioli](https://en.wikipedia.org/wiki/Luca_Pacioli) described in print in 1494 | Every cent comes from one account and goes to another | [The books](architecture/the-books.md) |
| [TLA+](https://lamport.azurewebsites.net/tla/tla.html), Leslie Lamport | Check a design in every state it can reach | [Correctness](correctness.md#the-design-checked-in-every-state) |
| [Jepsen](https://jepsen.io), Kyle Kingsbury | Break a real cluster, record what every client was told, and check it afterwards | [Correctness](correctness.md#the-real-system-while-we-break-it) |
| [Certificate Transparency, RFC 9162](https://www.rfc-editor.org/rfc/rfc9162.html), Ben Laurie, Eran Messeri and Rob Stradling, with the [checkpoint format](https://c2sp.org/tlog-checkpoint) from C2SP | A public log that can only grow, with short proofs | [0023](architecture/0023-the-books-are-sealed.md) |

## Speed

| Source | What we took from it | Where |
| --- | --- | --- |
| [Flat Combining and the Synchronization-Parallelism Tradeoff](https://people.csail.mit.edu/shanir/publications/Flat%20Combining%20SPAA%2010.pdf), Danny Hendler, Itai Incze, Nir Shavit and Moran Tzafrir, 2010 | Whoever is free does the work of everyone who is waiting. This is how payments share a transaction | [0024](architecture/0024-payments-that-arrive-together-share-a-transaction.md) |
| TCP, as in [Congestion Avoidance and Control](https://ant.isi.edu/csci551/images/6/6e/Jacobson88a.pdf), Van Jacobson and Michael J. Karels, 1988 | Grow until it gets slow, then shrink. This is how the groups find their size | [0024](architecture/0024-payments-that-arrive-together-share-a-transaction.md) |
| [UUIDv7, RFC 9562](https://www.rfc-editor.org/rfc/rfc9562.html#name-uuid-version-7), Kyzer R. Davis, Brad G. Peabody and Paul J. Leach | Ids that start with the time, so that new rows are stored close together | [0024](architecture/0024-payments-that-arrive-together-share-a-transaction.md) |
| [Lambda architecture](https://en.wikipedia.org/wiki/Lambda_architecture), Nathan Marz, and [its weak spot](https://www.oreilly.com/radar/questioning-the-lambda-architecture/), Jay Kreps | Add a complete, older part and a fast, recent part together when someone asks for a report | [0032](architecture/0032-reports-from-clickhouse.md) |
| [Google-Wide Profiling](https://research.google/pubs/pub36575/), Gang Ren, Eric Tune, Tipp Moseley, Yixin Shi, Silvius Rus and Robert Hundt<br>[Flame graphs](https://www.brendangregg.com/flamegraphs.html), Brendan Gregg<br>[rbspy](https://jvns.ca/profiler-project/), Julia Evans | Measure a little everywhere, all the time, and show which code is busy | [0034](architecture/0034-we-can-see-which-code-is-busy.md) |

## Our own ledger engine

| Source | What we took from it | Where |
| --- | --- | --- |
| [TigerBeetle](https://docs.tigerbeetle.com/about/architecture) | A database that only does debits and credits, in batches, and writes its log first | [0029](architecture/0029-a-ledger-engine-of-our-own.md) |
| [The LMAX Architecture](https://www.martinfowler.com/articles/lmax.html), as told by Martin Fowler | Balances in memory and a single thread | [0029](architecture/0029-a-ledger-engine-of-our-own.md) |
| [Simulation and Testing](https://apple.github.io/foundationdb/testing.html), FoundationDB, and [Will Wilson's talk](https://thestrangeloop.com/2014/testing-distributed-systems-w-slash-deterministic-simulation.html) about it | Run the real program in a simulated world that one number decides | [Correctness](correctness.md#the-ledger-engine-in-simulated-worlds) |
| [Protocol-Aware Deterministic Simulation Testing](https://tigerbeetle.com/blog/2026-08-20-protocol-aware-dst), Chaitanya Bhandari<br>[Swarm Testing](https://www.cefns.nau.edu/~adg326/issta12.pdf), Alex Groce, Chaoqiang Zhang, Eric Eide, Yang Chen and John Regehr | Look inside while simulating, and give each simulated world different troubles | [0029](architecture/0029-a-ledger-engine-of-our-own.md#whose-ideas-these-are) |
| [Protocol-Aware Recovery for Consensus-Based Storage](https://www.usenix.org/conference/fast18/presentation/alagappan), Ramnatthan Alagappan and others<br>[Can Applications Recover from fsync Failures?](https://www.usenix.org/conference/atc20/presentation/rebello), Anthony Rebello and others | What to do when a disk fails or a record is damaged | [0029](architecture/0029-a-ledger-engine-of-our-own.md#whose-ideas-these-are) |

## When things break, and releases

| Source | What we took from it | Where |
| --- | --- | --- |
| [Transactional outbox](https://microservices.io/patterns/data/transactional-outbox), as described by Chris Richardson | Save the event in the same transaction as the change, and publish it afterwards | [0002](architecture/0002-outbox-via-changefeeds.md) |
| [Cell-based architecture](https://docs.aws.amazon.com/wellarchitected/latest/reducing-scope-of-impact-with-cell-based-architecture/reducing-scope-of-impact-with-cell-based-architecture.html), Amazon Web Services | Several separate copies of the whole system, each for some of the customers | [0037](architecture/0037-cells.md) |
| [Slack's Migration to a Cellular Architecture](https://slack.engineering/slacks-migration-to-a-cellular-architecture/), Cooper Bethea, 2023 | Something half broken is worse than something gone, so we test both | [0037](architecture/0037-cells.md) |
| [Slicer: Auto-Sharding for Datacenter Applications](https://www.usenix.org/conference/osdi16/technical-sessions/presentation/adya), Atul Adya and others, Google, 2016 | How to choose which shop to move | [0037](architecture/0037-cells.md) |
| [Multi-region capabilities](https://www.cockroachlabs.com/docs/stable/multiregion-overview), Cockroach Labs | One database over three regions | [0035](architecture/0035-losing-a-region-loses-nothing.md) |
| [Diffy](https://blog.x.com/engineering/en_us/a/2015/diffy-testing-services-without-writing-tests), Twitter, 2015<br>[Scientist](https://github.com/github/scientist), GitHub | Send the same real requests to the old and the new version, and compare the answers | [0031](architecture/0031-a-new-version-must-give-the-same-answers.md) |
| [Feature Toggles](https://martinfowler.com/articles/feature-toggles.html), Pete Hodgson | The kinds of switches, and what each one costs to keep | [0027](architecture/0027-features-have-switches.md) |

## The data lake

| Source | What we took from it | Where |
| --- | --- | --- |
| [Being Data Driven At Stripe With Trino And Iceberg](https://www.dataengineeringpodcast.com/stripe-trino-iceberg-lakehouse-episode-430), Kevin Liu on the Data Engineering Podcast, 2024 | Iceberg tables for the history of a payments company | [0040](architecture/0040-a-lake-for-all-of-history.md) |
| [Write, audit, publish](https://www.slideshare.net/slideshow/whoops-the-numbers-are-wrong-scaling-data-quality-netflix/77278406), Netflix | Fill a table where nobody sees it, check it, and only then show it | [0040](architecture/0040-a-lake-for-all-of-history.md) |
| [The Kafka Connect sink for Iceberg](https://github.com/tabular-io/iceberg-kafka-connect/blob/main/docs/design.md), Tabular | Save how far we have read together with the rows, so that nothing is loaded twice | [0040](architecture/0040-a-lake-for-all-of-history.md) |

## The software it runs on

The [architecture page](architecture/README.md#the-services) shows everything jwallet is built with. The logos in the drawings belong to their owners. [This list](drawings/logos/README.md) says where each
file came from and under which licence.
