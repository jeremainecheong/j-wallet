# Cells

Three complete copies of jwallet on one machine, each with its own shops, wallets, core, mover and CockroachDB. One of them gets into trouble. The
design and where it comes from: [docs/architecture/0032](../../docs/architecture/0032-cells.md). The results:
[docs/scorecard.md](../../docs/scorecard.md#three-cells-one-of-them-in-trouble).

| question | command | takes |
|---|---|---|
| Three databases to try it on, beside your usual one | `make cells-up` | 4 min the first time, then 15 s |
| Do customers of the other cells notice a broken one? | `make cells-break` | 3 min |
| Do shops leave a cell that is too busy? | `make cells-busy` | 3 min |
| Do the specs that need several cells pass? | `make cells-specs` | 1 min |
| Delete the databases | `make cells-down` | |

It needs four processors: each database has one to itself, and the services and customers share the fourth. Use fresh databases for figures you want to publish.
`make cells-up` starts over.

## What the drills do

Customers arrive at random moments, whether or not anybody before them was served. Each places an order, pays from a wallet, and now and then gets a refund. All
their requests go through one caller with 48 threads, so a broken cell that could hold those would be felt by everybody. A request without an answer is repeated
with its key.

- **`break`** kills core, mover and database of cell a. Then it freezes all three, which is worse, because they take requests and never answer. Then it freezes
  only the database. Whoever needs nothing from cell a has to get an answer at the first try, all the time, or the run fails.
- **`busy`** sends six times the customers to the shops of cell a, until shops have left and nothing more happens.

`SHOPS` and `PER_SECOND` (in each cell), `LOCAL` (how many of 100 customers have their wallet where they shop), `BROKEN` (seconds), `RUSH` (times as many
customers) and `CALLER_THREADS` change the sizes.

`RECORDING=file.json` writes down what the page `/demo/cells` replays:

```
RECORDING=$PWD/web/lib/demo/cellsBreak.json make cells-up cells-break
RECORDING=$PWD/web/lib/demo/cellsBusy.json make cells-up cells-busy
```

## When a run passes

Everything customers were told is held against the books of all three cells: each payment is there once with its amount and there is none nobody knows of, every
shop is open in exactly one cell, every wallet and shop holds what the answers add up to, every journal adds up to zero, and what the cells owe each other
cancels out. Otherwise it says what is wrong and exits 1.

## Running cells

Every database needs the migrations and `db/live_moves.sql` (as root).

| setting | for | example |
|---|---|---|
| `CELL` | core, mover | `a` |
| `DATABASE_URL` | core, mover | the cell's own database |
| `CELL_DATABASES` | core, mover | `a=postgresql://... b=postgresql://...`, the same everywhere |
| `CORE_CELLS` | whoever calls core | `a=core-a:50051 b=core-b:50051`. First the cell from before there were cells |
| `CELL_BALANCE` | mover | `on` to let it move shops by itself |
| `CELL_METRICS_URL` | mover | the database's `/_status/vars` |

A name is written into rows and ids, so it stays with its cell for good. `ruby/core/bin/move-shop MERCHANT_ID b` moves a shop by hand, and the balancer then leaves it
alone. The mover logs `balance.sent`, `balance.brought_home` and `balance.stuck`. The last one, again and again, means that all cells are full.
