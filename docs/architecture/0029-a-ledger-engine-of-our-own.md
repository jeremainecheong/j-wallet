# 0029. Experimental ledger engine

Status: accepted as an experiment that runs beside the real ledger (2026-12-31)

## Context

One machine handles 754 payments a second, and the limit is the database: each payment costs it milliseconds of CPU time
([0024](0024-payments-that-arrive-together-share-a-transaction.md)). A general database locks rows, plans statements and keeps
indexes. A ledger needs very little of that. This experiment measures how fast a program that only keeps a ledger can be, and
whether it can be made safe enough for money.

## Decision

[`jwallet_engine`](../../python/packages/jwallet_engine) is such a program, in free-threaded Python. It replicates the real ledger
and is continuously compared with it. Nothing depends on it: payments are still recorded in CockroachDB, and if the engine stops
or is wrong, customers are not affected.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/engine-dark.svg"><img src="../images/engine-light.svg" width="100%" alt="The ledger engine. Network threads parse incoming requests. The log thread writes all waiting requests as one record to a write-ahead log on disk, and a replica on a second machine writes the same record to its own disk. Only when both have stored it does the single thread that owns the balances apply the changes and reply. Requests that arrive meanwhile go into the next record. The replica repairs corrupt records and can take over if the first machine is lost. A separate process makes snapshots from finished files. With 300 clients paying at once it confirms 38,990 payments a second. Below, the deterministic simulator: the same code with disk, network, clock and clients generated from one seed, and a checker that compares every reply with an independent model."></picture>

**Balances are in memory and owned by a single thread.** So there are no locks and no contention. The rules are in one file,
[`books.py`](../../python/packages/jwallet_engine/src/jwallet_engine/books.py), which uses no clock, disk or randomness, so it is
deterministic: the same requests in the same order always give the same balances and responses.

**Write-ahead log.** Every request is written to a log on disk before any balance changes and before any response is sent. After a
crash the engine replays the log and reaches the same state. While one record is being written, new requests are collected into
the next, so 300 clients share one write and no request waits for a batch to fill.

**Refusals are stored as well as successes,** as in core. A journal has an id, and the same id always returns the same response.

**A corrupt log is never truncated silently.** After a power failure the last record may be incomplete and has to be removed. A
confirmed record that was corrupted later looks the same, and must never be removed. One rule distinguishes them: a record is only
written once the previous one is safely on disk. So if a valid record follows a corrupt one, the corrupt one had been confirmed,
and the engine refuses to start.

**Synchronous replication.** Nothing is confirmed until a second machine, the replica, has it on disk too. The replica keeps a
byte-for-byte copy of the log. Each time it requests more records it reports its position, and only then does the engine apply the
changes and respond. The first version confirmed without a replica, and one loss was possible: if the very last record was
corrupted while the engine was stopped, no record followed it, so it looked incomplete. A single log cannot distinguish the two
cases, but two logs can. After a start the engine sends no responses until the replica has reported where its log ends. If that is
further than the engine's own log, it refuses to run until the record is restored.

- No confirmed record is lost if any one block on either machine is corrupted, or if one of the two machines is lost with its
  disk.
- A damaged engine recovers its records with `jwallet-engine repair`. A damaged replica requests them from the engine
  automatically.
- If the engine's machine is lost, the replica's folder is served instead (`serve COPY --new-copy`) and gets a new replica. The
  old engine can no longer confirm anything, because its replica no longer responds, so split brain is not possible.
- Positions reported before a restart are ignored after it, because a delayed old message could hide exactly the loss it should
  reveal. Only the designated replica counts, not any other copy that requests records.

**The engine stops after a failed write.** Retrying the sync may report success although the data was lost.

## Deterministic simulation testing

`make engine-simulate` runs the engine in a simulated environment where disk, network, clock and clients are all generated from
one seed. Power fails in the middle of a write, blocks are corrupted, messages are lost, duplicated, corrupted or delayed by three
seconds, the clock jumps by minutes, and the process crashes during startup. The same seed always produces the same run, so every
failure can be reproduced step by step:

```sh
jwallet-engine simulate --seed 7 --story
```

At the end [a checker](../../python/packages/jwallet_engine/src/jwallet_engine/simulator/judge.py) recomputes the ledger with a
simple independent model from the clients' requests, and compares every response with it. The faults it found, and how its own
detection was tested, are in [Correctness](../correctness.md#simulation-testing-of-the-ledger-engine)

## Costs and limits

- **It is fast because it does less.** It records journals. A payment in jwallet also has an order, a fraud check, an event and a
  reward. So [the comparison](../scorecard.md#ledger-engine) is with the ledger part alone, and jwallet as a whole would not
  become faster by the same factor.
- **All data has to fit in memory,** mainly the ids of all journals: about 180 bytes for each, so 16 GB would hold some 80
  million. Old ids are never removed, because idempotency would then depend on the clock.
- **Replication costs about 30%** with 300 clients paying at once: 38,990 payments a second instead of 55,534. With batches of a
  thousand, throughput is 7% lower, but 99th percentile latency doubles. Both were measured with the two programs on one machine.
  Between two machines every record also needs one network round trip.
- **It tolerates one fault at a time, and failover is manual.** If either machine is lost, nothing is confirmed until an operator
  promotes the replica or gives the engine a new one. A consensus group of three machines, as in TigerBeetle, continues
  automatically. If both disks lose the same record, it is gone.
- **An engine that is isolated from its replica still serves balance reads.** If the replica has been promoted in the meantime,
  those reads are stale. So the old engine has to be stopped first, if it can be reached.
- **`--alone` disables replication,** and restores the old limitation: if the engine stops within about 5 milliseconds of
  confirming a record, and that record is corrupted before the next start, a confirmed payment is lost.
- It has no authentication. By default it listens only on localhost.

## Not chosen

- **A faster language.** It would be several times faster. But all other compute services here use Python, and the engine also
  shows the benefit of free-threaded Python: 3.4 times as many payments as the standard build.
- **An existing engine.** [TigerBeetle](https://tigerbeetle.com) is the right choice for a company. The purpose here was to build
  one.
- **Moving payments onto it.** Payments, orders, events and keys change in one transaction today, and that guarantee matters more
  than speed.

## Sources

| Idea | From |
| --- | --- |
| A database only for debits and credits; single thread, batching, write-ahead log | [TigerBeetle](https://docs.tigerbeetle.com/about/architecture) |
| Balances in memory, single thread, input journal, snapshots | [The LMAX Architecture](https://www.martinfowler.com/articles/lmax.html), described by Martin Fowler |
| Running the real program in a simulation generated from a seed | FoundationDB: [Simulation and Testing](https://apple.github.io/foundationdb/testing.html), and Will Wilson's talk [Testing Distributed Systems with Deterministic Simulation](https://thestrangeloop.com/2014/testing-distributed-systems-w-slash-deterministic-simulation.html) |
| Checking internal state during simulation, not only responses | [Protocol-Aware Deterministic Simulation Testing](https://tigerbeetle.com/blog/2026-08-20-protocol-aware-dst) by Chaitanya Bhandari, TigerBeetle |
| Enabling a different subset of faults in each run, because some faults mask others | [Swarm Testing](https://www.cefns.nau.edu/~adg326/issta12.pdf) by Alex Groce, Chaoqiang Zhang, Eric Eide, Yang Chen and John Regehr |
| Distinguishing an incomplete record from a corrupted one | [Protocol-Aware Recovery for Consensus-Based Storage](https://www.usenix.org/conference/fast18/presentation/alagappan) by Ramnatthan Alagappan and others |
| Stopping after a failed sync, and not trusting the page cache afterwards | [Can Applications Recover from fsync Failures?](https://www.usenix.org/conference/atc20/presentation/rebello) by Anthony Rebello and others |

Waiting for a second machine is a standard technique for standby databases;
[PostgreSQL](https://www.postgresql.org/docs/current/warm-standby.html#SYNCHRONOUS-REPLICATION) calls it synchronous replication.
Our own contributions are the method for finding the end of the log (with the replica's reported position, or with an empty record
instead of a second write), the commit-by-commit comparison with a live ledger, and the code.
