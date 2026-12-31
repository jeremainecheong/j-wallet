# 0034. We can see which code is busy, all the time

Status: accepted (2027-01-01)

## Context

The processors are what limits how many payments one machine takes ([0024](0024-payments-that-arrive-together-share-a-transaction.md)). Metrics
say that they are busy, and traces how long a payment took, but neither says which code it was. Until now somebody had to start a profiler
by hand, guess which service to look at, and hope to catch the slow moment.

## Decision

**Every Ruby service says 19 times a second which line it is running, and CockroachDB which statement it is working on.**
[Pyroscope](https://github.com/grafana/pyroscope) adds that up and keeps it for a week. It is one more container in `make observe` and on Kubernetes, it is
free, and nothing leaves the machine.

- **Ruby** is read from outside by [rbspy](https://rbspy.github.io), which comes with Pyroscope's gem. It looks at the process's memory, so it neither
  stops the program nor waits for Ruby's lock. A service needs no code for it: `Jwallet::Telemetry.setup` starts it when `PYROSCOPE_SERVER_ADDRESS` is set.
- **The database** is a Go program and can profile itself. Alloy asks it to, one quarter of a minute after another. CockroachDB marks each sample with the
  statement, values taken out, so the answer is in processor seconds for each query. No slow query log says that, because most of
  what a query costs is spread over small parts that never look slow.
- **Three ways to look**: the Processor time dashboard in Grafana, `make profile` for a table in the terminal, and Pyroscope's own page to lay two versions
  over each other.

**No personal data gets in.** A profile has the names of functions and files. Statements come with their values taken out, and only their first 160
characters are kept. Pyroscope drops every other label the database sends.

## What it found first

At the highest load, 56% of core's time for a payment went to the fraud check, and most of that to turning up to 50 earlier checks of each customer into
Ruby hashes and objects, though the check of a wallet payment needs only six or seven of their eleven columns.

- The history is asked for without the columns no wallet rule reads, and comes as arrays. A test fails when a rule begins to need one.
- `pg` makes the hashes of every other lookup itself, in C, where we did it in Ruby.

With 300 people paying at once, five rounds in turns with the version before:

| | Before | After |
| --- | --- | --- |
| Payments a second, middle of five (lowest to highest) | 641 (637 to 654) | 734 (686 to 810) |
| Processor time in core for one payment | 1.45 ms | 1.14 ms |
| Processor time in the database for one payment | 3.10 ms | 2.43 ms |

What is left in core is flat: no function has more than about a tenth. The rest is the database's, and most of that is the one statement that writes the payment,
the commit, and the upkeep of its files.

## Why 19 times a second

At 100, which is the usual rate, reading core's 256 threads took about a tenth of its processor time under full load. Fewer samples only mean
waiting longer for the same picture. 19 and not 20, so that it never keeps step with work that starts on the second.

We also left out labels for each request. Setting them took a twentieth of core's time, and the name of the call is in every stack anyway.

## Not chosen

- **An eBPF profiler for the whole machine** (Parca, OpenTelemetry's, Alloy's own). It needs a privileged container with sight of the host's kernel, on
  the same machine as the money.
- **Datadog, Polar Signals and Grafana Cloud.** They do this well and cost money each month, or keep the data elsewhere.
- **Vernier or stackprof when needed.** Good tools, and still the right ones for a close look. They have to be started by somebody who already suspects something.

## Where the ideas come from

- Google, [Google-Wide Profiling](https://research.google/pubs/pub36575/) by Gang Ren, Eric Tune, Tipp Moseley, Yixin Shi,
  Silvius Rus and Robert Hundt: profile everything a little, always.
- Brendan Gregg, [flame graphs](https://www.brendangregg.com/flamegraphs.html).
- Julia Evans, [rbspy](https://jvns.ca/profiler-project/): reading a Ruby program's stack from outside.

## Consequences

Measured with everything on one 4 vCPU machine and the processors full, four rounds each in turns: 726 payments a second without any profiling and 689 with
all of it (Ruby, the database and Pyroscope itself). That is 5%, though rounds differ by more than that (716 to 742 without, 589 to 771 with). Below full load
nobody waits for it. Switched off, its code is not even loaded.

What it does not show:

- **Waiting that looks like work.** Ruby's sampler counts whichever thread holds the lock. `GRPC::Core::Call#run_batch` seems to take a quarter of core's time and
  mostly waits for the next call.
- **C code that let go of the lock**, such as a photo being made smaller.
- **Python and the website.** No profiler of this kind reads free-threaded Python yet. Both do little while people pay.
- **The live demo**, which does not run the dashboards.
