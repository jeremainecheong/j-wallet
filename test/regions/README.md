# Region failover tests

One database across three simulated regions, a replica of core in each, and customers who pay while a region fails. Design:
[docs/architecture/0035](../../docs/architecture/0035-losing-a-region-loses-nothing.md). Results:
[docs/scorecard.md](../../docs/scorecard.md#region-failover).

| question | command | takes |
|---|---|---|
| Start three regions on your computer, beside your usual database | `make regions` | 6 min the first time, and longer if core has to be built |
| What is the impact when a region fails, is isolated, or two fail at once? | `make regions-drill` | 13 min |
| How much latency does region redundancy add to a payment? | `make regions-speed` | 10 min |
| Is any answer wrong during random region, network and clock faults? | `make regions-torture` | 3 min, needs root and Linux |
| Stop and delete it | `make regions-down` | |

It needs Docker with about 8 GB of memory, and `uv`. `CASES=singapore,cut`, `RATE`, `AWAY` (seconds), `SEED` and `DURATION` change the runs.

## How a region is simulated

Everything in a region (two CockroachDB servers and core) shares one network namespace, which belongs to a small container that
runs [`cable.py`](cable.py). It gives the region an address on a virtual network card, and delays traffic to other regions by the
real round-trip time: 8 ms between Singapore and Kuala Lumpur, 17 ms between Singapore and Jakarta, 26 ms between Kuala Lumpur and
Jakarta. Linux can do the same with `tc netem`, but some kernels lack it, including Docker's on a Mac and the one in our cloud
sessions.

- **Lost**: its network stops first and then everything in it is killed. The other regions see only silence, as in a real
  disaster.
- **Cut off**: its network to the other regions stops, but it keeps running and customers still reach it. It must not confirm any
  payment.
- **Back**: its servers restart with their disks and copy what they missed.

To inspect it while it runs: `docker compose -f deploy/compose/docker-compose.regions.yml exec sg-1 ./cockroach sql --insecure`,
or the consoles on ports 8191 to 8193. [`db/regions_check.sql`](../../db/regions_check.sql) reports whether the database would
survive the loss of any region now.

## What the drill checks

Customers arrive at random times, independent of each other, 20 a second: two of three pay an order, the others send money. Each
uses the region that a load balancer would pick. After 2 seconds without an answer the same request, with the same key, goes to
another region.

Afterwards every answer is compared with the ledger: each confirmed payment and transfer exists once, nothing else does, every
wallet and shop has the balance the answers imply, and the whole ledger balances. Otherwise it reports what is wrong and exits 1.
