# Cells

Three complete copies of jwallet on one machine, each with its own shops, wallets, core, mover and CockroachDB. One of them fails
or is overloaded. Design and credits: [docs/architecture/0037](../../docs/architecture/0037-cells.md). The results:
[docs/scorecard.md](../../docs/scorecard.md#cells).

| question | command | takes |
|---|---|---|
| Start three databases, beside your usual one | `make cells-up` | 4 min the first time, then 15 s |
| Does a failed cell affect customers of the other cells? | `make cells-break` | 3 min |
| Are shops moved out of an overloaded cell? | `make cells-busy` | 3 min |
| Do the specs that need several cells pass? | `make cells-specs` | 1 min |
| Delete the databases | `make cells-down` | |

It needs four processors: one for each database, and the fourth for the services and the load generator. Use fresh databases for
figures you want to publish. `make cells-up` recreates them.

## What the drills do

Customers arrive at random times, independent of earlier requests (an open-loop load). Each places an order, pays from a wallet,
and sometimes gets a refund. All their requests go through one client with 48 threads, so a broken cell that blocked those threads
would affect everyone. A request without an answer is retried with its idempotency key.

- **`break`** kills core, mover and database of cell a. Then it freezes all three, which is worse, because they accept requests
  and never answer. Then it freezes only the database. Every request that does not need cell a must succeed at the first attempt
  throughout, or the run fails.
- **`busy`** sends six times the traffic to the shops of cell a, until shops have been moved out and the distribution is stable.

`SHOPS` and `PER_SECOND` (in each cell), `LOCAL` (how many of 100 customers have their wallet where they shop), `BROKEN`
(seconds), `RUSH` (traffic multiplier) and `CALLER_THREADS` change the run.

`RECORDING=file.json` records the data that the page `/demo/cells` replays:

```
RECORDING=$PWD/web/lib/demo/cellsBreak.json make cells-up cells-break
RECORDING=$PWD/web/lib/demo/cellsBusy.json make cells-up cells-busy
```

## Pass criteria

Every response to a customer is compared with the ledgers of all three cells: each confirmed payment exists once with its amount
and there are no unknown payments, every shop is open in exactly one cell, every wallet and shop has the balance the responses
imply, every journal sums to zero, and the amounts owed between cells cancel out. Otherwise it reports what is wrong and exits 1.

## Configuration

Every database needs the migrations and `db/live_moves.sql` (as root).

| setting | for | example |
|---|---|---|
| `CELL` | core, mover | `a` |
| `DATABASE_URL` | core, mover | the cell's own database |
| `CELL_DATABASES` | core, mover | `a=postgresql://... b=postgresql://...`, the same everywhere |
| `CORE_CELLS` | every client of core | `a=core-a:50051 b=core-b:50051`. The original cell comes first |
| `CELL_BALANCE` | mover | `on` to move shops automatically |
| `CELL_METRICS_URL` | mover | the database's `/_status/vars` |

A cell's name is stored in rows and ids, so it can never change. `ruby/core/bin/move-shop MERCHANT_ID b` moves a shop manually,
and the balancer then leaves that shop where it is. The mover logs `balance.sent`, `balance.brought_home` and `balance.stuck`.
Repeated `balance.stuck` entries mean that all cells are full.
