# 0024. Payments that arrive together share a transaction

Status: accepted (2026-12-30)

## Context

Paying from the wallet took about 18 round trips to the database and a commit of its own. One machine managed 129 payments a second and
no more: a second copy of core changed nothing, because the database's processor was busy with small statements and commits.

## Decision

Payments that wait at the same moment are paid in one transaction, with one statement for all of them where there used to be one each.
So are plain orders being created.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/together-dark.svg"><img src="../images/together-light.svg" width="100%" alt="Group commit. Before, each payment made 18 trips to the database and a commit of its own: 129 a second at most. Now whoever finds a lane free takes everybody who is waiting, and pays them all in one SERIALIZABLE transaction with 7 trips: 638 a second. A payment on its own waits for nobody. Somebody whose wallet the other lane is busy with waits for the next group. Each payment keeps a journal, an event and a key of its own."></picture>

**Who does the work.** The method is flat combining, from
[Flat Combining and the Synchronization-Parallelism Tradeoff](https://people.csail.mit.edu/shanir/publications/Flat%20Combining%20SPAA%2010.pdf)
(Danny Hendler, Itai Incze, Nir Shavit and Moran Tzafrir, 2010). A request that finds a lane free takes everybody who is waiting, does
the work for all and hands out the answers. There is no timer and no background thread: a payment on its own waits for nobody, and
the busier it gets the larger the groups. Each core has two lanes.

**How large.** As TCP finds out how much a network carries, a lane doubles its groups until one takes longer than 0.3 seconds. Then it grows
them by a little while they finish in time and cuts them by a third when they do not.

**Who goes together.** Two groups that need the same wallet would only wait for each other. So a lane leaves out anybody whose wallet
the other lane is busy with, and takes them next. Each group also picks one of the 16 [balance shards](performance.md#sharded-balances-a-busy-shop-is-not-one-long-queue)
that nobody else is writing to.

**What stays the same.** Everything is `SERIALIZABLE`, locked in the same order, with one journal, one payment, one event and one idempotency key per
payment, and nobody hears an answer before the commit is confirmed. In detail:

- Balances are checked in memory against locked rows, one payment after another, so two payments from one wallet cannot both spend its last dollar.
- A payment that is refused does not touch the others. Its refusal is stored under its key, as before.
- If the database refuses a group, its halves are tried, down to a single request. Each half reads its keys again.
- If the connection breaks during a commit, core does not guess. Everybody in the group is told to ask again, and their keys tell them how it ended.
- Two copies of one request in a group are one payment.
- Payments with something unusual about them, such as a deal or a discount, go one by one, on the old path.

`GROUP_COMMIT=0` turns it off. `GROUP_LANES`, `GROUP_MOST` and `GROUP_SECONDS` change its shape.

## Checked by

A [model of the design](../../proofs/Batches.tla) in every state it can reach, the specs in
[`payments_together_spec.rb`](../../ruby/core/spec/concurrency/payments_together_spec.rb), and random payments while core is killed (`make fuzz`, `make torture`).

## Not chosen

- **Waiting a few milliseconds to fill a group.** Every quiet moment would be slower, to no gain in a busy one.
- **Balances in memory, written later.** Much faster, and a crash loses confirmed payments.
- **Weaker isolation, or no fraud check or event for some payments.** The figures would look better and the books could be wrong.
- **One process that owns all balances.** It would have to be replaced within a moment whenever it dies, with nothing in doubt.

## Consequences

- One machine takes 4.9 times as many payments. The goal was ten. What is left is work for the database: a payment writes about 30 keys, among
  them three copies of each ledger line and eight for its fraud check. A bare script that only writes those rows reaches about 1,000 a second here, so
  ten times (1,290) needs fewer rows or more processors, not better grouping.
- At the highest load a payment waits for its group, about 0.4 seconds at the median. With few people paying it is as quick as before.
- A new rule for paying has to be written for many payments at once, or be added to `PaymentGroup::ALONE` or the check for unusual ones.
