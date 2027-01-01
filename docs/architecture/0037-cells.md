# 0037. Cell-based architecture

Status: accepted (2026-12-31)

## Sources

- **Cells.** Amazon Web Services, [Reducing the Scope of Impact with Cell-Based
  Architecture](https://docs.aws.amazon.com/wellarchitected/latest/reducing-scope-of-impact-with-cell-based-architecture/reducing-scope-of-impact-with-cell-based-architecture.html):
  several instances of the whole system that share no state, each serving part of the customers, behind a router that is as thin
  as possible.
- **Partial failures are worse than complete ones.** Cooper Bethea, [Slack's Migration to a Cellular
  Architecture](https://slack.engineering/slacks-migration-to-a-cellular-architecture/) (2023). This is why the tests include a
  frozen cell, not only a crashed one.
- **Choosing what to move.** Atul Adya and others, [Slicer: Auto-Sharding for Datacenter
  Applications](https://www.usenix.org/conference/osdi16/technical-sessions/presentation/adya) (Google, OSDI 2016). Its
  weighted-move algorithm picks the move with the best balance improvement for its cost.
- **How to move.** Stripe's design for live data migration, described in
  [0025](0025-a-shop-can-change-databases-while-it-sells.md).

This is a small independent implementation based on these publications. The differences are described below.

## Context

If the one database is slow, full or down, every shop is affected. More database servers do not help with shared faults: a bad
query plan, a broken migration, a locked table. And one very busy shop can slow down all others.

## Decision

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/cells-dark.svg"><img src="../images/cells-light.svg" width="100%" alt="jwallet as three cells. The router runs inside edge_api: it reads the cell from the ID, allows at most 16 waiting calls per cell, and stops calling a cell that does not respond. Each cell has its own core, mover and CockroachDB, and shares nothing. Cell A is overloaded, so its mover offers a shop to cell B, copies it there and switches it over while it keeps selling. Money from a wallet in one cell to a shop in another moves in three steps. No shared component can take all three cells down."></picture>

**A cell has its own core, mover and CockroachDB cluster.** Every shop and every wallet belongs to one cell. Nothing is shared:
there is no placement table, no central router and no central balancer.

**Ids contain the cell in which they were created.** Three digits of every new id identify its cell. This is only a hint.
Ownership is decided in the database, by the same row as in 0025 (`onboarding.merchants.lives_here`), and at most one cell says
yes.

**Client-side routing** (`CoreStub::Cells`). The caller sends the request to the cell in the id. If the shop has moved, that cell
responds `wrong_cell` with the new cell, which the caller caches, so a shop that moved no longer depends on its old cell. Redis
Cluster's `MOVED` works the same way.

**Three mechanisms isolate a failing cell.** They apply to every service that calls core:

| mechanism | in the caller | between cells |
| --- | --- | --- |
| Bulkhead: limited concurrency | 16 calls for each cell | 8 requests that need the same other cell, so that they never use all 16 slots |
| Deadline | edge_api's deadline of 8 s | 3 s, then the caller closes the connection |
| Circuit breaker | opens after 5 unanswered calls, then one probe a second | opens after 3, then one probe every half second |

A frozen process cannot close its connections. So each database also aborts a transaction from another cell after it has been idle
for a second, and releases its locks. (A mover, which copies whole shops, gets ten.)

If a cell is *down*, its shops are looked up in the other cells, with at most two concurrent calls. If a cell is only *full*, the
other cells are not asked. In the first version they were, and an overloaded cell spread its load to the other two.

**A wallet pays a shop in any cell.** Money crosses in the three steps of 0025: it leaves the wallet, arrives and pays in one
transaction in the other cell, and is settled in the wallet's cell. Refunds use the same steps in reverse. The balances between
the cells always sum to zero.

**Automatic rebalancing.** Each cell's mover checks its own database every five seconds:

1. Is its load above 70%, averaged over 20 seconds? A short burst does not trigger a move.
2. Which shops reduce the load most for the fewest rows copied? If one shop causes most of the load, the smaller shops move out
   and it keeps the cell to itself.
3. Does another cell have capacity? It is reserved in one transaction in that cell, so two busy cells cannot reserve the same
   capacity. No move raises a cell's load above 55%.
4. At most three shops move at a time, then the mover waits to measure the effect.

Shops return when the load of their original cell would be at most 40% with them, after ten minutes at the earliest. Manually
moved shops are not rebalanced.

## Not chosen

- **A router in front of all cells.** It would be a single point of failure.
- **A placement table.** It would also be a single point of failure, and could be out of date. An id needs no lookup, and a wrong
  hint costs one extra call.
- **A central balancer.** It would make better choices, but one fault in it would affect all cells at once.
- **Moving wallets.** It would allow a busy cell to shed all its load. But a wallet can pay in every cell, so it would have to be
  closed in all of them first.

## Consequences

- Without `CELL` and `CORE_CELLS` nothing changes. The live demo is one cell, and its page `/demo/cells` replays recorded runs and says so.
- **If a buyer's wallet is in the failed cell, they cannot pay from it at any shop** until the cell recovers. A payment in
  progress stays pending until then, and is then completed or refunded.
- If the other cell stops responding during the half second of a cutover, the shop stays closed until it responds, because the
  state of the other side is unknown.
- Only shops that sell with orders paid from a wallet can move, as in 0025. A moved shop has to return to its original cell before
  it can move to another one, and everything except orders, payments and refunds is still served by the original cell.
- Transfers between wallets in different cells are not supported yet. The sender gets a clear error and no money moves.
- About a third of a shop's load stays in the old cell: the debits from its customers' wallets.
- Nothing is shared, including the [feature flags](0027-features-have-switches.md): staff have to disable a feature in each cell.
- Isolation depends on the share of payments between cells. With four in five customers paying in the cell of their wallet, the
  healthy cells were not affected. With one in three, nearly two in five had to retry just after a frozen cell resumed, because
  all waiting clients retried at once. The ledger stayed correct.
- When all cells are busy, no shop moves (`balance.stuck` in the mover's log). Another cell is then needed.
- A new way to change a shop's money still has to go through `Placement`. How to run cells and test them: [test/cells](../../test/cells/README.md).
