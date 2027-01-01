# 0035. Multi-region database

Status: accepted (2027-01-01). Not switched on for the live demo, which is one server.

## Context

Three database servers in one location tolerate the loss of one server, but not of the location itself: a flood, a power failure,
a cable fault, or an error that takes down a whole cloud region. Until now recovery from that meant a new server and the last
backup, up to 15 minutes old.

The goal is to lose any one region without losing a confirmed payment and without manual failover, and to measure the cost during
normal operation.

## Decision

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/regions-dark.svg"><img src="../images/regions-light.svg" width="100%" alt="One CockroachDB database over three regions: Singapore, Kuala Lumpur and Jakarta, with round trips of 8, 17 and 26 milliseconds between them. Each has a replica of core and two database servers. Every row has five copies: two in Singapore, two in Kuala Lumpur and one in Jakarta. A commit needs three, so it is always stored in two regions. A load balancer sends customers to Singapore, the region that leads the ledger. If it is lost, Kuala Lumpur takes over. The regions are simulated on one machine."></picture>

**One database over three regions.** [`db/regions.sql`](../../db/regions.sql) configures a CockroachDB cluster with locality
settings to survive the loss of a region. Every row gets five replicas: two in the primary region, two in the secondary, one in
the third. A commit needs three of them, so a payment is stored in two regions before it is confirmed. Replication is synchronous,
so a failover loses no confirmed payments.

**Singapore, Kuala Lumpur, Jakarta.** The distance to the nearest second region determines commit latency, and these are three AWS
regions close together: round trips of 8, 17 and 26 ms ([cloudping.co](https://www.cloudping.co), medians, December 2026). Two
regions are not enough, because the one that holds the majority of votes could not be lost.

**One leading region.** The leaseholders of all rows are in Singapore, and move to Kuala Lumpur together when it is lost. Core
makes about a dozen sequential database calls per payment. In the leading region each takes about a millisecond, and only the
commit waits for a round trip between regions.

Occasionally Jakarta takes the lead during a failover instead, because Kuala Lumpur is not ready yet, and payments wait for round
trips between the two. The database corrects this at its next replica scan, by default every 10 minutes. This setup scans every 20
seconds (`COCKROACH_SCAN_INTERVAL`).

**Leader-aware health checks.** Every region has a replica of core, and all of them return correct results, but in a region
without the leaseholders a payment takes about eight times as long. So each replica checks once a second which region leads the
payment tables, and reports it in a separate gRPC health service,
[`jwallet.core.v1.near`](../../ruby/core/lib/jwallet/core/near_data.rb). A global load balancer sends traffic to the region that
reports healthy. This also covers failback: a region that returns has no leaseholders for a minute or two, and gets no traffic
until it does.

**A request without a response is retried in another region with the same idempotency key.** This is safe because the key is
stored in the same transaction as the payment, in all regions ([Idempotency](reliability.md#idempotency)).

## Cost

The same six servers and the same payments, with and without the simulated network latency, three alternating rounds each
(`make regions-speed`; medians):

| | no latency | three regions |
| --- | --- | --- |
| One client, median / 99% | 47 / 85 ms | 55 / 94 ms |
| 32 clients, median / 99% | 198 / 384 ms | 210 / 703 ms |
| Payments a second, 32 clients | 160 | 134 |

So each payment takes one extra round trip to Kuala Lumpur, and throughput under load is about a sixth lower, because payments
that update the same shop's balance wait for each other's commits. Six database servers, the load generator and core shared four
CPU cores, so these numbers can only be compared with each other.

## Verification

`make regions` builds the whole setup on one machine. Each region is a few containers on their own network, and traffic to another
region is delayed by the real network latency ([`cable.py`](../../test/regions/cable.py)). `make regions-drill` takes regions down
during payments, and `make regions-torture` injects random region, network and clock faults while [a
checker](../correctness.md#fault-injection-testing) verifies every response. Results:
[scorecard](../scorecard.md#region-failover).

**The latency and the failures are simulated.** One machine can verify the design and the time the database needs to detect a
failure. It does not cover real networks, which lose packets and slow down before they fail, or real load balancers, which have
their own detection time.

## Not chosen

- **A second cluster with asynchronous replication.** It always lags slightly behind. If the first cluster is lost, the most
  recent payments are lost too, and a person has to decide on the failover.
- **Rows stored near their customer** (`REGIONAL BY ROW`). It gives low latency in several regions at once. But a payment moves
  money between a wallet, a shop and our fee account, which would be in different regions, and shops that need a specific location
  can have [a cluster](0025-a-shop-can-change-databases-while-it-sells.md).
- **Regions further apart**, such as Singapore, Tokyo and Sydney. It is safer against one very large disaster, but every commit
  would wait about nine times as long.
- **A shorter failure detection timeout in CockroachDB.** This setup already uses 2 seconds instead of 6. With less, a short
  slowdown would trigger a failover.

## Consequences

- Nothing changes for a database without regions: core detects this and always reports healthy.
- A commit takes one extra round trip to Kuala Lumpur. While that region or Singapore is down, it takes the longer round trip to
  Jakarta.
- Losing two regions stops payments. No incorrect result is returned, and payments resume automatically when one of the two is
  back.
- Six servers in three places cost about twice as much as three in one, plus the traffic between regions. A multi-node cluster
  needs a free licence key after a week ([0002](0002-outbox-via-changefeeds.md)).
- Settings for a single table or index (`CONFIGURE ZONE`) conflict with `db/regions.sql`, which has to remove them first. It does
  so for the two that exist, and a test detects any new one.
- **Only the components needed for a wallet payment run in every region:** core and the database. Kafka, Temporal and Redis run in
  one region. If that region is lost, wallet payments continue, while card payments, payouts, emails and webhooks wait until those
  services run again. No work is lost, because all of it starts from rows in the database.
