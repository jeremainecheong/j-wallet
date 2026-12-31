# 0032. jwallet can be split into cells, and shops leave a busy one by themselves

Status: accepted (2026-12-31)

## Where this comes from

- **Cells.** Amazon Web Services, [Reducing the Scope of Impact with Cell-Based
  Architecture](https://docs.aws.amazon.com/wellarchitected/latest/reducing-scope-of-impact-with-cell-based-architecture/reducing-scope-of-impact-with-cell-based-architecture.html):
  several copies of the whole system that share no state, each for a part of the customers, behind the thinnest possible router.
- **Something half broken is worse than something gone.** Cooper Bethea, [Slack's Migration to a Cellular
  Architecture](https://slack.engineering/slacks-migration-to-a-cellular-architecture/) (2023). Why we test a cell that is frozen, not only one that is dead.
- **What to move.** Atul Adya and others, [Slicer: Auto-Sharding for Datacenter
  Applications](https://www.usenix.org/conference/osdi16/technical-sessions/presentation/adya) (Google, OSDI 2016). Its weighted move: of all moves take
  the one that evens things out most for what it costs.
- **How to move.** Stripe's design for live data moves, which [0025](0025-a-shop-can-change-databases-while-it-sells.md) is about.

This is our own small version, written from what they published. What we did differently is said below.

## Context

One database that is slow, full or gone stops every shop. More servers behind it do not help with the faults they all share: a bad query plan, a
broken migration, a table everybody is waiting for. And one very busy shop can make everybody else wait.

## Decision

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/cells-dark.svg"><img src="../images/cells-light.svg" width="100%" alt="jwallet as three cells. The caller, edge_api, holds the router itself: it reads from an id in which cell it was made, lets at most 16 calls wait for one cell, and stops asking a cell that does not answer. Each cell has its own core, its own mover and its own CockroachDB, and shares nothing. Cell A is too busy, so its mover asks cell B for room, copies a shop there and switches it over while it sells. Money from a wallet in one cell to a shop in another crosses in three steps. Nothing stands in the middle that could take all three down."></picture>

**A cell is a core, a mover and a CockroachDB cluster of its own.** Every shop and every wallet belongs to one. Nothing is shared: no table of who lives
where, no central router and no central balancer.

**An id says where it was made.** Three digits of every new id are the mark of its cell. That is only a hint. The database decides, by the same row as in
0025 (`onboarding.merchants.lives_here`), and at most one cell says yes.

**The router is in the caller** (`CoreStub::Cells`). It asks the cell the id names. A cell that knows better answers `wrong_cell` with the name, which the
caller remembers, so a shop that moved needs nothing from the cell it left. Redis Cluster's `MOVED` works the same way.

**Three walls keep one cell's trouble there.** All of them count for every service that calls core:

| wall | in the caller | between cells |
| --- | --- | --- |
| At most so many wait | 16 calls for each cell | 8 requests that need the same other cell, so that they never take all 16 places |
| Nobody waits for long | edge_api's deadline of 8 s | 3 s, then the connection is cut from this side |
| Nobody asks what does not answer | after 5 silent calls, but for one a second | after 3, but for one every half second |

A process that is frozen cannot cut anything. So each database also gives up on a transaction from another cell once that has been silent for a second, and
unlocks what it had locked. (A mover, which copies whole shops, gets ten.)

Shops of a cell that is *down* are looked for in the others, by two calls at a time. A cell that is only *full* is no reason to ask anybody else.
In the first version it was, and an overloaded cell sent its customers to make the other two busy as well.

**A wallet pays a shop in any cell.** Money crosses in the three steps of 0025: it leaves the wallet, arrives and pays in one transaction there, and is
settled at home. Refunds come home the same way. What the cells owe each other always adds up to zero.

**Shops leave a busy cell by themselves.** Each cell's mover looks at its own database, every five seconds:

1. Is it above 70% busy, on average over 20 seconds? A short rush moves nobody.
2. Which shops help most for the fewest rows to copy? If one shop is most of the load, its small neighbours leave and it gets the cell for itself.
3. Is there room? It is asked for in the other cell, in one transaction there, so two busy cells cannot both be promised the same room. No move fills
   a cell beyond 55%.
4. At most three shops, then it waits to see what came of it.

They come home when home would be at most 40% busy with them, after ten minutes at the earliest. A shop somebody moved by hand is left alone.

## What we ruled out

- **A router in front of all cells.** It would be the one thing that takes them all down.
- **A table of which shop is where.** The same, and it could be wrong. An id needs no lookup, and a wrong guess costs one more call.
- **One balancer that sees everything.** It would choose better. It could also be wrong for everybody at once.
- **Moving wallets.** It would let a busy cell shed all its work. A wallet can pay in every cell, so it would have to be closed in all of them first.

## Consequences

- Without `CELL` and `CORE_CELLS` nothing changes. The live demo is one cell, and its page `/demo/cells` replays recorded runs and says so.
- **If a buyer's wallet is in the broken cell, they cannot pay from it anywhere** until the cell is back. A payment caught halfway stays "on its way" until then,
  and is then finished or given back.
- If the other cell goes silent during the half second of a switch, the shop stays closed until it answers. Nobody may guess.
- Only shops that sell with orders paid from a wallet can move, as in 0025. A shop that is away has to come home before it goes elsewhere, and everything
  but orders, payments and refunds is still asked of the cell it was made in.
- Friends whose wallets are in different cells cannot send each other money yet. They are told so, and nothing moves.
- A shop leaves about a third of its work behind: money leaving the wallets of its customers.
- Nothing is shared, and that includes the [switches for features](0027-features-have-switches.md): staff turn a feature off in each cell.
- How well a cell is shut off depends on how much goes between them. With four in five customers paying where their wallet is, nobody in the healthy
  cells noticed anything. With one in three, up to a third of them had to ask again in the half minute after a frozen cell woke up, because everybody who
  had waited came back at once. No money was wrong.
- When all cells are busy, nobody moves (`balance.stuck` in the mover's log). Then it takes another cell.
- A new way to change a shop's money still has to go through `Placement`. How to run cells and test them: [test/cells](../../test/cells/README.md).
