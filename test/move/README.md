# Moving a busy shop between databases

A shop's books move from one CockroachDB cluster to another, and back, while customers pay it. The design and where it
comes from: [docs/architecture/0025](../../docs/architecture/0025-a-shop-can-change-databases-while-it-sells.md).
The results: [docs/scorecard.md](../../docs/scorecard.md).

| question | command | takes |
|---|---|---|
| Two clusters to try it on, in memory, beside your usual database | `make move-up` | 2 min |
| Does anyone notice four round trips? | `make move-drill` | 2 min |
| Is a cent lost when the mover and core are killed at every step? | `make move-kills` | 3 min |
| Do the specs that need two clusters pass? | `test/move/run.sh specs` | 1 min |
| Can any order of steps go wrong? | `proofs/check.py moving` | 15 s |
| Delete the clusters | `make move-down` | |

## What the drill does

It starts two copies of core and one mover, all real processes, and gives a shop 20,000 old sales. Customers then arrive at
random moments and never wait for each other: 15 a second at the busy shop and 5 at the shop next door, which stays
where it is. Each places an order and pays from a wallet. Some tap twice, some get a refund, some have an empty wallet.

- **`calm`** moves the busy shop there and back. A customer who is told anything but the right answer fails the run.
- **`kills`** kills the mover (SIGKILL) just before every step of a switch, in both directions, and one copy of core
  every second time. Nobody helps: the payments that wait must open the shop again by themselves. Customers repeat a
  request only when nobody answered it, with the same key.

`BUSY_PER_SECOND`, `QUIET_PER_SECOND`, `HISTORY`, `ROUNDS` and `STAY` (seconds between moves) change the sizes.

`RECORDING=file.json` writes down what customers saw during a `calm` run: every payment with its time, and each step of each
switch. The page `/demo/move` replays `web/lib/demo/moveRecording.json`. To replace it, run with nothing else on the machine:
`ROUNDS=1 RECORDING=$PWD/web/lib/demo/moveRecording.json make move-drill`.

## When a run passes

Afterwards everything that customers were told is held against the books of both clusters:

1. every payment somebody was told of is there once, with its amount, and there is no payment nobody knows of,
2. every wallet and both shops hold what the answers add up to,
3. on each cluster every journal adds up to zero and every balance is the sum of its postings,
4. the shop's rows are the same on both sides, table by table, and what the clusters owe each other cancels out.

Otherwise it says what is wrong and exits 1. `calm` also fails when anybody saw an error.

## Moving a real shop

Both clusters need the migrations and `db/live_moves.sql` (as root). Core and `ruby/core/bin/mover` need
`SECOND_DATABASE_URL`. Then:

```
ruby/core/bin/move-shop MERCHANT_ID second   # ask for it; the mover does the work
ruby/core/bin/move-shop status
ruby/core/bin/move-shop check MERCHANT_ID    # compare every row again
ruby/core/bin/move-shop MERCHANT_ID home
```

The mover may be stopped or killed at any time. Run one; a second one does no harm, but the two get in each other's way.
