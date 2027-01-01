# 0024. Payments that arrive together share a transaction

Status: accepted (2026-12-30)

## Context

Paying from the wallet took about 18 round trips to the database and a commit of its own. One machine managed 129 payments a second and
no more: a second copy of core changed nothing, because the database's processor was busy with small statements and commits.

## Decision

Payments that wait at the same moment are paid in one transaction, with one statement for all of them where there used to be one each.
So are plain orders being created.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/together-dark.svg"><img src="../images/together-light.svg" width="100%" alt="Group commit. Before, each payment made 18 trips to the database and a commit of its own: 108 a second at most. Now whoever finds a lane free takes everybody who is waiting, and pays them all in one SERIALIZABLE transaction with 7 trips: 754 a second. A payment on its own waits for nobody. Somebody whose wallet the other lane is busy with waits for the next group. Each payment keeps a journal, an event and a key of its own."></picture>

**Who does the work.** The method is flat combining, from
[Flat Combining and the Synchronization-Parallelism Tradeoff](https://people.csail.mit.edu/shanir/publications/Flat%20Combining%20SPAA%2010.pdf)
(Danny Hendler, Itai Incze, Nir Shavit and Moran Tzafrir, 2010). A request that finds a lane free takes everybody who is waiting, does
the work for all and hands out the answers. There is no timer and no background thread: a payment on its own waits for nobody, and
the busier it gets the larger the groups. Each core has two lanes.

**How large.** As TCP finds out how much a network carries, a lane doubles its groups until one takes longer than 0.6 seconds. Then it grows
them by a little while they finish in time and cuts them by a third when they do not.

**Who goes together.** Two groups that need the same wallet would only wait for each other. So a lane leaves out anybody whose wallet
the other lane is busy with, and takes them next. Each lane also keeps one of the 16 [balance shards](performance.md#sharded-balances-payments-to-a-busy-shop-do-not-queue)
for itself while it works, and moves to another when the database reports a conflict.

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

- One machine took 4.9 times as many payments after this, and takes 7 times as many after the second step below. The goal was ten.
- At the highest load a payment waits for its group, about 0.4 seconds at the median. With few people paying it is as quick as before.
- A new rule for paying has to be written for many payments at once, or be added to `PaymentGroup::ALONE` or the check for unusual ones.

## The second step

Once payments shared transactions, what was left was work for the database: about 30 keys for each payment, and statements planned again and again.

- **Nine index entries fewer** (migrations `0530` and `0531`). Ledger lines have the primary key `(journal_id, id)`, so they are found by their
  journal without another index. An order has at most one successful payment by each method, and that rule now covers
  the lookups two more indexes were kept for. Indexes that only cards, reversals or declines need no longer hold wallet payments. No rule was dropped for this.
- **Statements are planned once for a connection.** The text stays the same and the values go beside it.
- **More than this needs more processors.** All four are about 90% busy at the limit, and the database spends 2.8 ms of processor time on a payment. Ten
  times would leave less than 4 ms for the database, core and the test itself together. Other group sizes, three lanes, Ruby's compiler and
  its garbage collection settings were tried, and none made a difference larger than the noise between runs.

## The third step: years of business in the books

All of the above was measured on small books and new customers. With 22 million payments and 102 million ledger lines, and with the
customers and shops of those books paying, the same code took 282 payments a second, and a payment cost the database three times the work.
Three changes brought that to 447, and none of them made small books slower:

- **Ids that begin with one digit and the time.** With random ids each new row lands somewhere else among a hundred million, and the database
  has to fetch that place from disk first. [`Ids.fresh`](../../ruby/gems/jwallet-shared/lib/jwallet/shared/ids.rb) puts new rows in sixteen places instead. It is the idea of
  [UUIDv7](https://www.rfc-editor.org/rfc/rfc9562.html#name-uuid-version-7) (Kyzer R. Davis, Brad G. Peabody, Paul J. Leach), with a digit in front so that writes do not all go to one
  range of CockroachDB. Old ids stay as they are. 19% more payments.
- **Groups may take 0.6 seconds, not 0.3.** When each lookup takes longer, groups that had to be done in 0.3 became small, and small groups cost more for
  each payment. People wait less this way, because the queue is shorter: 28% more payments.
- **One lookup for all shops of a group**, where it was one for each shop that core had not seen before.

## The fourth step: the fraud check

Once we could [see which code is busy](0034-we-can-see-which-code-is-busy.md), the fraud check turned out to be more than half of core's work for a payment. It read
eleven columns of up to 50 earlier checks for each customer and made Ruby objects of them all. Now it reads the few it needs, as plain arrays. On small
books that took one machine from 641 to 734 payments a second, the middle of five rounds in turns. The machine was slower that day than for the
second step, so do not compare the 734 with the 754 above. What is left in core is spread thinly.
