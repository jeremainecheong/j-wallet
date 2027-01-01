# Feature flag drills

`make feature-drill` runs all three (1 minute). It needs `make up migrate seed` and the gems of `ruby/core`. The design and the
results are in [docs/architecture/0027](../../docs/architecture/0027-features-have-switches.md).

| `test/features/run.sh` | What it does |
| --- | --- |
| `stop` | Eight clients create invoices continuously on two replicas of core. The feature is turned off on one replica, 20 times. Measures how long each replica still accepts new ones |
| `heal` | `broken_core.rb` is a core in which payments that share a transaction always fail. 200 buyers pay there, 16 at a time, and retry as the app does. Measures how many see an error, and checks that everyone pays exactly once |
| `cost` | Measures the overhead of checking whether a shop has a feature |

It changes feature flags in the database it runs against and turns them on again at the end.
