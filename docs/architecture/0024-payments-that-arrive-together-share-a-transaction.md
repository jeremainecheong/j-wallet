# 0024. Group commit for concurrent payments

Status: accepted (2026-12-30)

## Context

Each wallet payment took about 18 round trips to the database and its own commit. One machine reached at most 129 payments a
second. A second replica of core did not help, because the database's CPU was saturated with small statements and commits.

## Decision

Payments that are waiting at the same time are committed in one transaction, with one statement for the whole batch instead of one
per payment. Creating simple orders is batched the same way.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/together-dark.svg"><img src="../images/together-light.svg" width="100%" alt="Group commit. Before, each payment made 18 round trips to the database and its own commit: 108 a second at most. Now a free lane takes all waiting payments and commits them in one SERIALIZABLE transaction with 7 round trips: 754 a second. A single payment does not wait for a batch. If a wallet is in use by the other lane, its payment waits for the next batch. Each payment keeps its own journal, event and idempotency key."></picture>

**Batching.** The method is flat combining, from [Flat Combining and the Synchronization-Parallelism
Tradeoff](https://people.csail.mit.edu/shanir/publications/Flat%20Combining%20SPAA%2010.pdf) (Danny Hendler, Itai Incze, Nir
Shavit and Moran Tzafrir, 2010). A request that finds a free lane takes all waiting requests, processes them as one batch and
returns the results. There is no timer and no background thread: a single payment does not wait, and batches grow with load. Each
core has two lanes.

**Batch size.** It adapts like TCP congestion control: a lane doubles its batch size until a batch takes longer than 0.6 seconds.
After that it increases the size in small steps while batches finish in time and cuts it by a third when they do not.

**Avoiding conflicts.** Two batches that need the same wallet would block each other. So a lane skips payments whose wallet is in
use by the other lane, and includes them in its next batch. Each lane also reserves one of the 16 [balance
shards](performance.md#sharded-balances) while it works, and switches to another when the database reports a conflict.

**Guarantees that stay the same.** Everything is `SERIALIZABLE`, locked in the same order, with one journal, one payment, one
event and one idempotency key per payment, and no response is sent before the commit is confirmed. In detail:

- Balances are checked in memory against locked rows, one payment after another, so two payments from one wallet cannot both spend
  the same money.
- A payment that is refused does not touch the others. Its refusal is stored under its key, as before.
- If the database rejects a batch, it is split in half and retried, down to a single request. Each half reads its idempotency keys
  again.
- If the connection breaks during a commit, the outcome is unknown. Every client in the batch is told to retry, and the
  idempotency key returns the actual result.
- Duplicate requests in a batch result in one payment.
- Payments with special cases, such as a deal or a discount, are processed one by one on the original path.

`GROUP_COMMIT=0` turns it off. `GROUP_LANES`, `GROUP_MOST` and `GROUP_SECONDS` configure it.

## Verification

A [TLA+ model of the design](../../proofs/Batches.tla) checked in every reachable state, the specs in
[`payments_together_spec.rb`](../../ruby/core/spec/concurrency/payments_together_spec.rb), and random payments while core is
killed (`make fuzz`, `make torture`).

## Not chosen

- **Waiting a few milliseconds to fill a batch.** It would add latency at low load and gain nothing at high load.
- **Balances in memory, written later.** Much faster, and a crash loses confirmed payments.
- **Weaker isolation, or no fraud check or event for some payments.** Throughput would be higher, but the ledger could become
  incorrect.
- **One process that owns all balances.** It would need instant failover without any transaction in doubt.

## Consequences

- One machine took 4.9 times as many payments after this, and takes 7 times as many after the second step below. The goal was ten.
- At peak load a payment waits for its batch, about 0.4 seconds at the median. At low load latency is unchanged.
- A new payment rule has to be written for a whole batch, or be added to `PaymentGroup::ALONE` or the check for unusual ones.

## The second step

After group commit, the remaining cost was in the database: about 30 keys written per payment, and statements that were planned
repeatedly.

- **Nine index entries fewer** (migrations `0530` and `0531`). Ledger lines have the primary key `(journal_id, id)`, so they are
  found by their journal without another index. An order has at most one successful payment per method, and the unique index for
  that rule now also serves the lookups of two other indexes. Indexes needed only for cards, reversals or declines no longer
  include wallet payments. No constraint was dropped for this.
- **Prepared statements.** Each statement is planned once per connection, and values are passed as parameters.
- **More than this needs more processors.** All four are about 90% busy at the limit, and the database spends 2.8 ms of processor
  time on a payment. Ten times would leave less than 4 ms for the database, core and the test itself together. Other batch sizes,
  three lanes, Ruby's JIT compiler and garbage collection settings were tried, and none made a difference larger than the
  variation between runs.

## The third step: large ledgers

All results above were measured with a small ledger and new customers. With 22 million payments and 102 million ledger lines, and
with existing customers and shops paying, the same code reached 282 payments a second, and each payment cost the database three
times as much work. Three changes raised that to 447, and none of them slowed down small ledgers:

- **Time-ordered ids with a one-digit prefix.** With random ids each new row lands in a random position among a hundred million,
  and the database has to read that block from disk first. [`Ids.fresh`](../../ruby/gems/jwallet-shared/lib/jwallet/shared/ids.rb)
  puts new rows in sixteen positions instead. It is based on
  [UUIDv7](https://www.rfc-editor.org/rfc/rfc9562.html#name-uuid-version-7) (Kyzer R. Davis, Brad G. Peabody, Paul J. Leach), with
  a prefix digit so that writes are spread over several CockroachDB ranges. Old ids stay as they are. 19% more payments.
- **A batch may take 0.6 seconds, not 0.3.** With slower lookups, the 0.3-second limit led to small batches, and small batches
  cost more per payment. Larger batches shorten the queue, so customers wait less: 28% more payments.
- **One lookup for all shops in a batch**, instead of one for each shop not yet cached by core.

## The fourth step: the fraud check

[Continuous profiling](0034-we-can-see-which-code-is-busy.md) showed that the fraud check was more than half of core's CPU time
per payment. It read eleven columns of up to 50 earlier checks for each customer and made Ruby objects of them all. Now it reads
only the columns it needs, as plain arrays. With a small ledger that raised one machine from 641 to 734 payments a second, the
median of five alternating rounds. The machine was slower that day than for the second step, so the 734 cannot be compared with
the 754 above. The remaining CPU time in core has no single hot spot.
