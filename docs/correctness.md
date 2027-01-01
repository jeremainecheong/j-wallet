# Correctness

Conventional tests only cover expected cases. This page describes how we look for unexpected ones, and what has been proven, tested or neither.
The methods are model checking with [TLA+](https://lamport.azurewebsites.net/tla/tla.html) and fault injection in the style of
[Jepsen](https://jepsen.io). The properties we check come from two Stripe posts, [credited below](#ideas-from-stripe).

<picture><source media="(prefers-color-scheme: dark)" srcset="images/proving-dark.svg"><img src="images/proving-light.svg" width="100%" alt="How the money rules are checked. Proven: five kinds of TLA+ model go through every order of events in a small world, the largest 2,419,427 states, and 21 mistakes made on purpose are all found. Tested: 24 clients move money between a few wallets while database servers, copies of core, the network and clocks are broken at random; a judge replays everything in the database&#x27;s own order. 65 breakages, 5,525 confirmed, none wrong. Watched: every cent on its way belongs to an open payout, refund, hold or dispute, or an alert is raised."></picture>

| | Scope | Result | Command |
| --- | --- | --- | --- |
| **Proven**, for the design | Every order of events in a small model: 2 or 3 requests, two wallets, lost and duplicated messages, crashes | 8 models hold, the largest in all 2,419,427 states | `make prove` |
| **Tested**, on the running system | Random failures in three database servers and two `core` replicas while 24 clients move money | 65 failures in 10 minutes: 5,525 confirmed payments, transfers and refunds, none lost, duplicated or out of order | `make copies torture` |
| **Monitored**, continuously | All money in transit matches an open payout, refund, hold or dispute | An alert on any mismatch | `monitoring.clearing` |

## Model checking

[`proofs/`](../proofs) specifies the money logic in TLA+, a formal specification language. Each database transaction or message is one step, and the model checker, TLC,
tries every possible order of steps.

| Model | Failures covered | Invariants |
| --- | --- | --- |
| [Requests](../proofs/Requests.tla): transfers, payments, refunds | Duplicate, late or lost requests. `core` crashes between any two steps | Money is conserved. No wallet goes below zero. A request moves money at most once. Confirmations are true, and **rejections are final**. An order is paid once and never over-refunded. Retries eventually get a response |
| [Card payments](../proofs/CardPayments.tla) | Late or missing responses from Stripe, webhooks in any order, a retry with another card or the wallet | The customer pays once |
| [Payouts](../proofs/Payouts.tla) | Lost responses, lost workflows, a revoked Stripe key, payouts returned by the bank | The shop is never paid twice, and money returns to its balance only if it is not on its way to the bank |
| [Batches](../proofs/Batches.tla): many payments in one transaction | Concurrent leaders, commits without a response, split batches of which one half fails, concurrent individual commits | Same as Requests |
| [Moves](../proofs/Moves.tla): a shop changes databases | The migration process crashes at any step or stalls during another switchover. Several payments roll back one switchover at once | At most one side accepts payments, and it has all of them. A closed shop always reopens |

**Checking the models.** We planted 21 bugs, such as a key stored after the money
moved, a rejection that was not saved, and a balance read without a lock. TLC finds all of them and prints the shortest sequence of events that leads to each.

**Limitations.** The proof covers the design, not the Ruby code. It is complete for the small model, but
gives no guarantee for larger ones. It assumes that transactions are atomic and that Stripe behaves as
documented.

## Fault injection testing

`make torture` uses a few wallets with small balances, so that clients compete for the same money. They make transfers, pay for the
same order at once, refund the same payment at once, and keep reading balances. Some clients disconnect after 5 ms.
Duplicate requests arrive seconds after the original has finished. Meanwhile, failures are injected:

- a `core` replica is killed, or frozen and resumed later
- a database server is killed, frozen, isolated from the others, partially partitioned, or unreachable from `core`
- a database server's clock is off by up to 350 ms, which CockroachDB must tolerate, or jumps by up to 5 seconds, after which it must shut itself down

Then [a checker](../python/packages/jwallet_loadgen/src/jwallet_loadgen/verdict.py) compares what every client saw with what the
database committed. It verifies that:

- no confirmed transaction is missing, no rejected one went through, none was applied twice, and all duplicates of a request got the same response
- replayed in commit order, no wallet goes below zero and the final balances are correct
- the commit order matches real time, and every balance read was correct at some moment during the read

Together, this is strict serializability for each account. Finding a valid order is a hard problem in general. Here the
database provides the commit order, so checking takes only seconds, regardless of the length of the run.

Five runs of two minutes on 2026-12-30, on one cloud machine (4 vCPU, 16 GB) that ran everything. `--seeds 11,12,13,14,15` repeats the
same failures in the same order, but not with identical timing.

| | |
| --- | ---: |
| Injected failures | 65: 21 isolated servers, 14 clock errors, 13 kills, 17 freezes |
| Confirmed, and in the ledger exactly once | 5,525 |
| Rejected, and never applied later | 31,812 |
| No response; outcome determined from the ledger | 112, of which 13 went through |
| Responses to duplicate requests, all identical to the first | 43,284 |
| Balance reads, each correct at some moment during the read | 18,883 |
| Lost, duplicated, out of order or incorrect | **0** |

Most rejections are intentional. With small balances, every wallet stays close to zero, where bugs are most likely.

**Group commit.** Committing concurrent payments together introduces new failure cases, so we repeated the
test with 120 clients that mostly pay (`RUSH=1`): three runs of two
minutes with all failure types (seeds 31, 32, 33), and one with only clock errors (seed 36). Out of 47 injected failures and 7,797 confirmed
requests, 3,509 of them in shared transactions of up to 22, none was lost, duplicated or out of order. The
database never rejected a group because of one payment in it. That case is covered by the model and by the tests of `core`.

**Three regions.** The same test on [a database with three simulated regions](architecture/0035-losing-a-region-loses-nothing.md)
adds failed, isolated and partially partitioned regions (`make regions-torture`). Four runs of 90 to 120 seconds on
2026-12-31 (seeds 11 to 14, the last with `RUSH=1`) had 27 injected failures, 13 of them a lost or isolated region. 3,187 requests were
confirmed and 4,918 rejected. None was lost, duplicated, out of order or incorrect.

**Known weakness.** A single wrong clock can still cause an outage. In the clock-only run, a second database server shut down besides the
one with the wrong clock. For 38 seconds, until both were restarted, almost no requests were answered. No response was incorrect.

**Checking the test.** We planted seven bugs in `core`, one at a time (`make torture-mistakes`): a key stored after
the money moved, an unsaved rejection, balances that were a second old, balances written back without a lock, and for
group commit, all payments checked against the same balance, responses sent to the wrong clients, and missing keys. All seven
were caught within a 12-second run. The checker itself is tested with 14 kinds of planted errors.

**Limitations.** A clean run only shows that nothing went wrong in that run. Everything ran on one machine. The test covers
wallet payments. Cards, payouts and Stripe are covered by the models and by [other tests](../test/README.md). CockroachDB gives
a weaker guarantee for payments that share no account, which may be recorded in a different order. This cannot cause a wrong balance,
and the checker counts how often it happens (never, in these runs).

## Bugs found

**A sent payout could be returned to the shop.** If Stripe received a transfer but its response was lost, and our API key was revoked before the
retry, Stripe answered "not allowed". Our code treated this as proof that nothing had been sent and returned the money
to the shop, which would then have been paid twice. This needs a lost response and a revoked key within a few
minutes, which is easy to miss in tests. We found it while writing the payout model, which must define what every response
means. "Not allowed" says nothing about the first attempt, so the payout now waits and is looked up again once the key works.
It never happened in practice, because jwallet has only processed test money.

**A retryable error was reported as final.** While a database server's clock was wrong, the other servers rejected its messages, and `core`
returned an unknown error, which clients do not retry. No balances were wrong, but users would have seen a failure instead of a
short delay. The first run with a clock error exposed this. `core` now returns a retryable error.

**A frozen `core` replica blocked others.** A replica that freezes during a payment still holds the locks on that wallet and
shop, and nothing released them. With three regions and a frozen replica, only five requests were answered in
18 seconds. No response was incorrect. The database now ends transactions that have been idle for 5 seconds. If the
replica resumes, it gets an error and retries the request.

**An earlier bug, for comparison.** Until PR 118, a transfer could go through after it had been rejected
([scorecard](scorecard.md#accuracy)). Random testing found it at the time. With the bug added to the model, TLC finds it in 7 steps and 1 second.

## Simulation testing of the ledger engine

[Our own ledger engine](architecture/0029-a-ledger-engine-of-our-own.md) is an experiment that runs alongside the real ledger and is not used for payments. It is designed for deterministic simulation testing: its code never
accesses the clock, disk or network directly, so a simulator can replace them. One number, the seed, determines
every event: power failures, partial writes, disk corruption, lost, duplicated, damaged or late messages, and clock jumps. Most simulations have two machines, and one of them may be lost permanently. The same seed always gives the same
sequence of events. [FoundationDB](https://apple.github.io/foundationdb/testing.html) has tested its database that way for more than ten years, and [TigerBeetle](https://docs.tigerbeetle.com/) its ledger.

Afterwards, a checker recalculates the ledger independently from the requests. It verifies that every response fits a valid order of events, that every balance is correct, that
no wallet is below zero, that the ledger sums to zero, that every confirmed journal exists exactly once, and that every client got a response once the failures ended.

**200,400 simulations in half an hour on 4 processors, with 96 million journals, 358,246 power failures and 261,523 kills: no errors.** (1 January 2027.) `make engine-simulate MINUTES=30`

**Checking the simulator.** `make engine-mistakes` plants 21 bugs in the engine, one at a time, such as responding before data is on disk, skipping a sync after a restart, truncating the log at a corrupt record, and forgetting rejections. All 21 were found, sixteen of them within 33 simulations,
the others in the 101st, 146th, 336th, 1,852nd and 2,589th.

**Bugs found during development:**

- The replica received the newest record before it was durable. After a power failure, the engine correctly dropped that record, and the replica no longer matched. It now receives a record only once another follows it.
- The same problem occurred after a restart, where the engine treated the last record it had read as durable. This requires a restart, a power failure within milliseconds and a corrupt block in that record. It appeared
  after about 20,000 simulations. It is now one of the 21 planted bugs, and the simulator creates this situation more often.
- After a restart, a balance was returned with the position "as of record 29", where record 29 was empty. When that record was corrupted and dropped, the next read returned "as of record 28".
  No balance was wrong, but the position went backwards. This took 207,574 simulations to appear. The checker now verifies this number at the end of every simulation, and would find it in the first.
- The replica skipped an unreadable record and continued with the next file.
- The replica could cause a loss it was meant to prevent. When it requested a damaged record again, its request implied that its log ended there. If the engine had lost its newest record at the same moment, it assumed
  that its log was complete and overwrote that record. This happened in 7 of 191,000 simulations. A damaged replica now reports that its log continues, and this is also one of the 21 planted bugs.
- The checksum did not cover the padding at the end of a record, so damage there was replicated undetected.

**A wrong assumption.** A single log cannot detect corruption of its very last record. We had assumed that this was only possible within 5 milliseconds of the write. Two of 74,300 simulations showed
that the record is at risk for as long as the engine is stopped. The engine [now has a replica](architecture/0029-a-ledger-engine-of-our-own.md#decision), and nothing is confirmed until a second machine has it on disk.

**Result with a replica.** The simulator now also damages the last record on either machine and destroys whole machines, one fault at a time. In the run above,
the engine recovered a record that only its replica still had 37,999 times, and 48,038 machines were lost with their disks. No confirmed payment was lost. If the engine confirms without waiting for the replica, the simulator finds it in the 28th simulation.
In the 30% of simulations with a single machine, the last record is still excluded, because that loss cannot be prevented there.

**Limitations.** The simulation covers the engine's logic, log, replica and client. Threads, sockets and the real disk are only tested by `make engine-drill`, which repeatedly kills the real program. No real power failure was tested. The simulated
disk fails in the ways we assume real disks fail.

## Ideas from Stripe

- **[Because nobody likes being charged twice](https://stripe.dev/blog/because-nobody-likes-being-charged-twice)**, by Ben Smith, and
  [Designing robust and predictable APIs with idempotency](https://stripe.com/blog/idempotency), by Brandur Leach: every request
  that moves money carries a key, so it can be retried until there is a response. Differences here: the key is saved in the
  same transaction as the money, rejections are stored like successes, keys
  are kept for 30 days instead of one, and the guarantee is verified in the model and on the running system.
- **[Ledger](https://stripe.dev/blog/ledger-stripe-system-for-tracking-and-validating-money-movement)**: Stripe can explain more than 99.9999% of
  its money by monitoring accounts that should return to zero. Our ledger is far smaller and in one database, and open payouts, refunds, holds,
  disputes and bank top-ups change in the same transactions as the ledger. Both therefore [have to match](../db/migrations/0470_clearing.sql) to the cent at all
  times, for every shop, and [an alert](runbooks/ledger.md#unexplainedmoney) reports any mismatch.
