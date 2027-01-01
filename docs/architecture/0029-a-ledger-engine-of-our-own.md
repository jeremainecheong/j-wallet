# 0029. A ledger engine of our own, beside the ledger

Status: accepted as an experiment that runs beside the real ledger (2026-12-31)

## Context

One machine takes 754 payments a second, and what limits it is the database: each payment costs it milliseconds of work
([0024](0024-payments-that-arrive-together-share-a-transaction.md)). A general database locks rows, plans statements and keeps indexes. A ledger
needs very little of that. How fast is a program that can do nothing else, and could anybody trust it with money?

## Decision

[`jwallet_engine`](../../python/packages/jwallet_engine) is such a program, in free-threaded Python. It follows the real ledger and is
compared with it all the time. Nothing depends on it: payments are still recorded in CockroachDB, and if the engine stops or is wrong, no customer notices.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/engine-dark.svg"><img src="../images/engine-light.svg" width="100%" alt="The ledger engine. Requests arrive at network threads, which take them apart. The log thread writes everybody who is waiting as one record to a log on disk, and a copier on another machine writes it to its own disk. Only when both have it does the one thread that owns the balances change them and answer. Whoever arrives meanwhile goes into the next record. The copy gives damaged records back, and can take over if the first machine is lost. Snapshots are made by a process that reads the finished files. With 300 people paying at once it confirms 38,990 payments a second. Below: the same code runs in a made-up world where disk, network, clock and customers follow from one seed, and a judge compares every answer with a second set of books."></picture>

**Balances are in memory, and only one thread touches them.** So there are no locks and nothing to wait for. The rules are one file,
[`books.py`](../../python/packages/jwallet_engine/src/jwallet_engine/books.py), without a clock, a disk or anything random in it: the same requests in the same order
always give the same balances and the same answers.

**The log is the ledger.** Every request is written to a log on disk before anything changes and before anybody gets an answer. After a
crash the engine reads it again and arrives at the same books. While one record is on its way to the disk, whoever arrives goes into the
next, so 300 people share one write and nobody waits for a group to fill.

**Every no is kept as well as every yes,** as in core. A journal has an id, and the same id gets the same answer for ever.

**A damaged log is never cut short quietly.** After a power cut the last record may be half written, and has to go. A record that was
confirmed long ago and has gone bad looks just the same, and must never go. One rule tells them apart: a record is only written when the one before it is
safely on disk. So if anything valid comes after a bad record, it had been confirmed, and the engine refuses to start.

**Nothing is confirmed before a second machine has it on disk too.** That machine, the partner, keeps a copy of the log, the same byte for byte. With each question for more it says how far
it has come, and only then does the engine change the books and answer. The first version confirmed alone, and one loss was possible: the very last record goes bad while the engine is stopped, nothing is behind it, and it looks half written.
No single log can tell. Two can: after a start the engine says nothing until the partner has told where its log ends, and if that is further than its own, it refuses to work until the record is brought back.

- Any one block on either machine may go bad, or one of the two machines may be lost with its disk, and everything that was ever confirmed is still there.
- A damaged engine gets its records back with `jwallet-engine repair`. A damaged copy asks the engine for them by itself.
- If the engine's machine is gone, the copy's folder is served instead (`serve COPY --new-copy`) and gets a copy of its own. The old engine cannot confirm anything any more, because its partner no longer answers it, so there are never
  two that both say yes.
- What the partner said before a start does not count after it: an old message that arrives late would hide just the loss that it should show. And only the one partner counts, not any copy that asks.

**After a failed write it stops.** Asking the disk again may get a yes that is not true.

## A simulator that tries to break it

`make engine-simulate` runs the engine in a made-up world where disk, network, clock and customers all follow from one number, the seed. The power
goes in the middle of a write, blocks go bad, messages are lost, doubled, damaged or three seconds late, the clock jumps by minutes, and the process dies while
it is still starting. A seed always tells the same story, so whatever goes wrong can be watched again, step by step:

```sh
jwallet-engine simulate --seed 7 --story
```

At the end [a judge](../../python/packages/jwallet_engine/src/jwallet_engine/simulator/judge.py) works the books out a second time, in the simplest way and from what the customers meant, and compares
every answer anybody ever got. What it found, and whether it would notice mistakes, is in [Is the money ever wrong?](../correctness.md#the-ledger-engine-in-simulated-worlds)

## What it costs, and what it does not do

- **It is fast because it does less.** It records journals. A payment in jwallet also has an order, a fraud check, an event and a reward. So
  [the comparison](../scorecard.md#our-own-ledger-engine) is with the ledger part alone, and jwallet would not become as many times faster by using it.
- **Everything has to fit in memory,** above all the ids of all journals: about 180 bytes for each, so 16 GB would hold some 80 million. Forgetting old ids would
  trust the clock with the promise that nothing happens twice, so it does not.
- **Waiting for the second machine costs about 30%** with 300 people paying at once: 38,990 payments a second instead of 55,534. With lists of a thousand the middle is 7% lower, but the slowest 1% wait twice as long. Both were measured with the two
  programs on one machine. Between two machines every record also waits for one trip over the network and back.
- **It survives one fault at a time, and it does not decide by itself.** If either machine is gone, nothing is confirmed until a person starts the copy or gives the engine a new one. Three machines that agree, as TigerBeetle has,
  go on alone. If both disks lose the same record, it is gone.
- **An engine that is cut off from its partner still answers questions about balances.** If the copy has taken over meanwhile, those answers are old. So the old engine has to be stopped first, if it can be reached.
- **`--alone` leaves the second machine out,** and brings the old limit back: if the engine stops within about 5 milliseconds of confirming a record, and that very record goes bad before the next start, a confirmed payment is lost.
- It has no passwords. It listens on its own machine unless told otherwise.

## Not chosen

- **A faster language.** It would be several times faster. Everything else around here that computes is Python, and this is also where free-threaded Python shows what it is
  worth: 3.4 times as many payments as the usual build.
- **An existing engine.** [TigerBeetle](https://tigerbeetle.com) is what a company should use. Building one was the point.
- **Moving payments onto it.** Payments, orders, events and keys change in one transaction today, and that is worth more than speed.

## Whose ideas these are

| Idea | From |
| --- | --- |
| A database that does debits and credits and nothing else; one thread, batches, the log first | [TigerBeetle](https://docs.tigerbeetle.com/about/architecture) |
| Balances in memory, one thread, a journal of what came in, snapshots | [The LMAX Architecture](https://www.martinfowler.com/articles/lmax.html), as told by Martin Fowler |
| Running the real program in a simulated world that follows from a seed | FoundationDB: [Simulation and Testing](https://apple.github.io/foundationdb/testing.html), and Will Wilson's talk [Testing Distributed Systems with Deterministic Simulation](https://thestrangeloop.com/2014/testing-distributed-systems-w-slash-deterministic-simulation.html) |
| Looking inside while simulating, not only at the answers | [Protocol-Aware Deterministic Simulation Testing](https://tigerbeetle.com/blog/2026-08-20-protocol-aware-dst) by Chaitanya Bhandari, TigerBeetle |
| Each world has some troubles and not others, because with all of them some hide the rest | [Swarm Testing](https://www.cefns.nau.edu/~adg326/issta12.pdf) by Alex Groce, Chaoqiang Zhang, Eric Eide, Yang Chen and John Regehr |
| Telling a half-written record from one that went bad | [Protocol-Aware Recovery for Consensus-Based Storage](https://www.usenix.org/conference/fast18/presentation/alagappan) by Ramnatthan Alagappan and others |
| Stopping after a failed sync, and not believing the system's cache afterwards | [Can Applications Recover from fsync Failures?](https://www.usenix.org/conference/atc20/presentation/rebello) by Anthony Rebello and others |

Waiting for a second machine is as old as databases with a standby; [PostgreSQL](https://www.postgresql.org/docs/current/warm-standby.html#SYNCHRONOUS-REPLICATION) calls it synchronous replication. Ours are the way the end of the log is found, with the copy's word
or with an empty record instead of a second write, comparing with a live ledger commit by commit, and
the code.
