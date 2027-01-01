# 0034. Continuous profiling

Status: accepted (2027-01-01)

## Context

CPU time limits how many payments one machine can handle ([0024](0024-payments-that-arrive-together-share-a-transaction.md)).
Metrics show CPU usage, and traces show how long a payment took, but neither shows which code used the time. Until now an engineer
had to start a profiler manually, guess which service to profile, and do so while the problem was occurring.

## Decision

**Every Ruby service is sampled 19 times a second by line of code, and CockroachDB by SQL statement.**
[Pyroscope](https://github.com/grafana/pyroscope) aggregates the samples and keeps them for a week. It is one more container in
`make observe` and on Kubernetes, it is free, and no data leaves the machine.

- **Ruby** is sampled from outside by [rbspy](https://rbspy.github.io), which comes with Pyroscope's gem. It reads the process's
  memory, so it neither pauses the program nor waits for Ruby's global lock (GVL). Services need no extra code:
  `Jwallet::Telemetry.setup` starts it when `PYROSCOPE_SERVER_ADDRESS` is set.
- **The database** is a Go program with a built-in profiler. Alloy collects its profiles continuously, in intervals of a quarter
  of a minute. CockroachDB labels each sample with the statement, without its values, so the result is CPU seconds per query. A
  slow query log does not show this, because most of the CPU time goes to fast queries that run very often.
- **Three ways to view it**: the Processor time dashboard in Grafana, `make profile` for a table in the terminal, and Pyroscope's
  own page to compare two versions.

**No personal data is collected.** A profile contains the names of functions and files. Statements are stored without their values
and cut to 160 characters. Pyroscope drops every other label the database sends.

## First finding

At peak load, 56% of core's CPU time per payment went to the fraud check, mostly for converting up to 50 earlier checks of each
customer into Ruby hashes and objects, although the check of a wallet payment needs only six or seven of their eleven columns.

- The history is now loaded as arrays, without the columns that no wallet rule reads. A test fails if a rule starts to need one of
  them.
- For all other lookups `pg` builds the hashes in C, instead of our code in Ruby.

With 300 concurrent buyers, five rounds alternating with the previous version:

| | Before | After |
| --- | --- | --- |
| Payments a second, median of five (lowest to highest) | 641 (637 to 654) | 734 (686 to 810) |
| CPU time in core per payment | 1.45 ms | 1.14 ms |
| CPU time in the database per payment | 3.10 ms | 2.43 ms |

The remaining CPU profile of core is flat: no function uses more than about a tenth. The rest is in the database, mostly the one
statement that writes the payment, the commit, and storage compaction.

## Why 19 samples a second

At 100, the usual rate, sampling core's 256 threads took about a tenth of its CPU time under full load. A lower rate only means
that it takes longer to collect enough samples. The rate is 19 and not 20 so that sampling does not synchronise with work that
starts on the second.

Labels per request are not used. Setting them took a twentieth of core's CPU time, and the name of the call is in every stack
anyway.

## Not chosen

- **An eBPF profiler for the whole machine** (Parca, OpenTelemetry's, Alloy's own). It needs a privileged container with access to
  the host's kernel, on the same machine as the ledger.
- **Datadog, Polar Signals and Grafana Cloud.** They have a monthly cost or store the data externally.
- **Vernier or stackprof on demand.** They are still the right tools for detailed analysis, but have to be started manually once a
  problem is suspected.

## Sources

- Google, [Google-Wide Profiling](https://research.google/pubs/pub36575/) by Gang Ren, Eric Tune, Tipp Moseley, Yixin Shi, Silvius
  Rus and Robert Hundt: continuous profiling of every service at a low sampling rate.
- Brendan Gregg, [flame graphs](https://www.brendangregg.com/flamegraphs.html).
- Julia Evans, [rbspy](https://jvns.ca/profiler-project/): reading a Ruby program's stack from outside.

## Consequences

Measured with everything on one 4 vCPU machine at full CPU load, four alternating rounds each: 726 payments a second without any
profiling and 689 with all of it (Ruby, the database and Pyroscope itself). That is 5%, though rounds differ by more than that
(716 to 742 without, 589 to 771 with). Below full load it has no effect on latency. When disabled, its code is not loaded.

Limits:

- **Idle time that looks like CPU time.** Ruby's sampler counts the thread that holds the global lock.
  `GRPC::Core::Call#run_batch` appears to use a quarter of core's time but mostly waits for the next call.
- **C code that has released the lock**, such as image resizing, is not shown.
- **Python and the website** are not profiled. No profiler of this kind supports free-threaded Python yet. Both do little work
  during payments.
- **The live demo** is not profiled, because it does not run the dashboards.
