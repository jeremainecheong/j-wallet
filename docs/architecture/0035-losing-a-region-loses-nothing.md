# 0035. Losing a region loses nothing

Status: accepted (2027-01-01). Not switched on for the live demo, which is one server.

## Context

Three database servers in one place survive a broken server. They do not survive that place: a flood, a power failure, a cable, or a
mistake that takes a whole cloud region away. Until now the answer to that was the last backup, up to 15 minutes old, and a new server.

We want any one region to disappear without a confirmed payment being lost and without anybody having to do something, and we want
to know what that costs on an ordinary day.

## Decision

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/regions-dark.svg"><img src="../images/regions-light.svg" width="100%" alt="One CockroachDB database over three regions: Singapore, Kuala Lumpur and Jakarta, 8, 17 and 26 milliseconds apart there and back. Each has a copy of core and two database servers. Every row has five copies: two in Singapore, two in Kuala Lumpur, one in Jakarta, and a commit needs three, so it has always left the region where it was made. A load balancer sends customers to the region that leads the ledger, Singapore. If it is lost, Kuala Lumpur leads and customers go there. The regions are simulated on one machine."></picture>

**One database over three regions.** [`db/regions.sql`](../../db/regions.sql) turns a CockroachDB cluster whose servers say where they are
into one that survives the loss of a region. Every row gets five copies: two in the primary region, two in the secondary, one in the third.
A commit needs three of them, so before anybody hears "paid" the payment is in two regions. There is no copy that is a little behind, and so
no payments that a failover forgets.

**Singapore, Kuala Lumpur, Jakarta.** The nearest second region sets the price of every commit, and these are three AWS regions close
together: 8, 17 and 26 ms there and back ([cloudping.co](https://www.cloudping.co), middle values, December 2026). Two regions are not enough. Whichever holds
the majority of the votes is one that cannot be lost.

**One region leads.** The leaders of all rows are in Singapore, and move to Kuala Lumpur together when it is lost. Core asks the
database a dozen things for each payment, one after the other. Next to the leaders each takes about a millisecond, and only the commit waits for
a trip.

Now and then Jakarta takes the lead in that moment instead, because Kuala Lumpur is not ready yet, and payments wait for trips between the two. The database
notices when it next goes through all it holds, every 10 minutes unless told otherwise. The regions do it every 20 seconds (`COCKROACH_SCAN_INTERVAL`).

**Core says whether it is near the leaders.** Every region has a copy of core and any of them gives right answers, but far from the leaders
a payment takes about eight times as long. So each copy looks once a second at who leads the tables of a payment, and says so in a gRPC health service of
its own, [`jwallet.core.v1.near`](../../ruby/core/lib/jwallet/core/near_data.rb). A load balancer between regions sends people to the one that says yes.
That settles the way back, too: a region that returns has no leaders for a minute or two, and gets nobody until it does.

**A request that got no answer goes to another region with the same key.** That is safe for the same reason as always: the key is saved with the
money, in all regions ([Nothing happens twice](reliability.md#nothing-happens-twice)).

## What it costs

The same six servers and the same payments, with the distances and as if all stood next to each other, three times each in turns
(`make regions-speed`; the middle results):

| | next to each other | three regions |
| --- | --- | --- |
| One customer at a time, median / 99% | 47 / 85 ms | 55 / 94 ms |
| 32 at a time, median / 99% | 198 / 384 ms | 210 / 703 ms |
| Payments a second, 32 at a time | 160 | 134 |

So a payment pays for one trip to Kuala Lumpur, and a busy ledger does about a sixth less, because those who want the same shop's balance wait for
each other's trips. Six database servers, the load and core shared four processors, so these numbers are for comparing with each other only.

## How we know

`make regions` builds all of it on one computer. A region is a few containers with a network of their own, and what they send to another region is held
back for as long as the real trip takes ([`cable.py`](../../test/regions/cable.py)). `make regions-drill` takes regions away while customers pay, and
`make regions-torture` breaks regions, cables and clocks at random while [the judge](../correctness.md#the-real-system-while-we-break-it) checks every answer.
Results: [scorecard](../scorecard.md#losing-a-whole-region).

**The distances and the disasters are simulated.** One machine shows that the design is right and how long the database needs to notice. It does not
show real cables, which lose packets and get slower before they fail, or real load balancers, which take their own time to notice.

## Not chosen

- **A second cluster that follows the first.** It is always a moment behind. When the first is lost, so are the payments of that moment,
  and somebody has to decide that it is really gone.
- **Rows that live near their customer** (`REGIONAL BY ROW`). It makes several regions quick at once. But a payment moves money between a wallet, a
  shop and our fees, which would live in different regions, and shops that need a place of their own can have [a cluster](0025-a-shop-can-change-databases-while-it-sells.md).
- **Regions further apart**, such as Singapore, Tokyo and Sydney. Safer from one very large disaster, and every commit waits about nine times as long.
- **Telling CockroachDB to give up on a silent server sooner.** The regions already use 2 seconds instead of 6. Less, and a slow moment looks like a disaster.

## Consequences

- Nothing changes for a database without regions: core notices and always says that it is near.
- A commit costs one trip to Kuala Lumpur more. While that region or Singapore is away, it costs the longer trip to Jakarta.
- Losing two regions stops payments. Nobody is told anything wrong, and they go on by themselves when one of the two is back.
- Six servers in three places cost about twice as much as three in one, plus the traffic between regions. A cluster of several needs a free
  licence key after a week ([0002](0002-outbox-via-changefeeds.md)).
- Settings for a single table or index (`CONFIGURE ZONE`) get in the way of `db/regions.sql`, which has to put them aside first. There are two,
  and it does, with a test for the next one.
- **Only what a payment needs is in every region:** core and the database. Kafka, Temporal and Redis run in one place. If that is the lost one, wallet
  payments go on, while card payments, payouts, emails and webhooks wait until those run again. Their work is not lost, because all of it starts from rows in the database.
