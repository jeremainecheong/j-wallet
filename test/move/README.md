# Live migration of a shop between databases

A shop's data moves from one CockroachDB cluster to another, and back, while customers pay it. Design and credits:
[docs/architecture/0025](../../docs/architecture/0025-a-shop-can-change-databases-while-it-sells.md). Results:
[docs/scorecard.md](../../docs/scorecard.md).

| question | command | takes |
|---|---|---|
| Start two in-memory clusters, beside your usual database | `make move-up` | 2 min |
| Do customers see errors during four round trips? | `make move-drill` | 2 min |
| Is any money lost when the mover and core are killed at every step? | `make move-kills` | 3 min |
| Do the specs that need two clusters pass? | `test/move/run.sh specs` | 1 min |
| Is every order of steps safe? | `proofs/check.py moving` | 15 s |
| Delete the clusters | `make move-down` | |

## What the drill does

It starts two copies of core and one mover, all real processes, and gives a shop 20,000 old sales. Customers then arrive at random
times, independent of each other: 15 a second at the busy shop and 5 at a second shop, which does not move. Each places an order
and pays from a wallet. Some send a request twice, some get a refund, some have an empty wallet.

- **`calm`** moves the busy shop there and back. Any wrong answer to a customer fails the run.
- **`kills`** kills the mover (SIGKILL) just before every step of a switch, in both directions, and one replica of core every
  second time. Nothing restarts the move from outside: the waiting payments must reopen the shop themselves. Customers retry a
  request, with the same key, only when they got no answer.

`BUSY_PER_SECOND`, `QUIET_PER_SECOND`, `HISTORY`, `ROUNDS` and `STAY` (seconds between moves) change the run.

`RECORDING=file.json` records what customers saw during a `calm` run: every payment with its time, and each step of each switch.
The page `/demo/move` replays `web/lib/demo/moveRecording.json`. To replace it, run with nothing else on the machine:
`ROUNDS=1 RECORDING=$PWD/web/lib/demo/moveRecording.json make move-drill`.

## Pass criteria

Afterwards every response to a customer is compared with the ledgers of both clusters:

1. every confirmed payment exists once, with its amount, and there are no unknown payments,
2. every wallet and both shops have the balance the responses imply,
3. on each cluster every journal sums to zero and every balance is the sum of its postings,
4. the shop's rows are the same on both sides, table by table, and the amounts owed between clusters cancel out.

Otherwise it reports what is wrong and exits 1. `calm` also fails if any customer saw an error.

## Moving a shop manually

Both clusters need the migrations and `db/live_moves.sql` (as root). Core and `ruby/core/bin/mover` need
`SECOND_DATABASE_URL`. Then:

```
ruby/core/bin/move-shop MERCHANT_ID second   # ask for it; the mover does the work
ruby/core/bin/move-shop status
ruby/core/bin/move-shop check MERCHANT_ID    # compare every row again
ruby/core/bin/move-shop MERCHANT_ID home
```

The mover may be stopped or killed at any time. Run only one: a second is safe, but slows both down.
