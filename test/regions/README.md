# Losing a whole region

One database spread over three simulated regions, a copy of core in each, and customers who pay while a region disappears. The design and its
reasons: [docs/architecture/0035](../../docs/architecture/0035-losing-a-region-loses-nothing.md). The results:
[docs/scorecard.md](../../docs/scorecard.md#losing-a-whole-region).

| question | command | takes |
|---|---|---|
| Three regions on your computer, beside your usual database | `make regions` | 6 min the first time, and longer if core has to be built |
| What do people notice when a region is lost, cut off, or two are lost at once? | `make regions-drill` | 13 min |
| What does being ready for it cost a payment? | `make regions-speed` | 10 min |
| Is any answer wrong while regions, cables and clocks break at random? | `make regions-torture` | 3 min, needs root and Linux |
| Stop and delete it | `make regions-down` | |

It needs Docker with about 8 GB of memory, and `uv`. `CASES=singapore,cut`, `RATE`, `AWAY` (seconds), `SEED` and `DURATION` change the runs.

## How a region is simulated

Everything in a region (two CockroachDB servers and core) shares one network namespace, which belongs to a small container that runs
[`cable.py`](cable.py). It gives the region an address on a virtual network card, and what is sent to another region's address waits as long as the
trip between the real places takes: 8 ms from Singapore to Kuala Lumpur and back, 17 to Jakarta, 26 between those two. Linux can do the
same with `tc netem`, but not every kernel has it, Docker's on a Mac and ours in the cloud among them.

- **Lost** means that its cables go silent first and then everything in it is killed. The others see what they would see of a real disaster: nothing.
- **Cut off** means that its cables go silent while it runs on, and customers still reach it. It must not tell anybody "paid".
- **Back** means that its servers start again with the disks they had, and copy what they missed.

Look around while it runs: `docker compose -f deploy/compose/docker-compose.regions.yml exec sg-1 ./cockroach sql --insecure`, or the
consoles on ports 8191 to 8193. [`db/regions_check.sql`](../../db/regions_check.sql) says whether any region could be lost right now.

## What the drill checks

Customers arrive at random moments and never wait for each other, 20 a second: two of three pay an order, the others send money. Each asks the region
that a load balancer would pick. After 2 seconds without an answer the same request, with the same key, goes to another region.

Afterwards every answer is held against the books: each confirmed payment and transfer is there once, nothing else is, every wallet and shop holds what
the answers add up to, and the whole ledger balances. Otherwise it says what is wrong and exits 1.
