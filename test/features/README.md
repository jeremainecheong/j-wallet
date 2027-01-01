# How fast a feature switch works

`make feature-drill` runs all three (1 minute). It needs `make up migrate seed` and the gems of `ruby/core`. The design is in
[docs/architecture/0027](../../docs/architecture/0027-features-have-switches.md), and so are the results.

| `test/features/run.sh` | What it does |
| --- | --- |
| `stop` | Eight clients make invoices without a pause at two copies of core. The feature is stopped at one copy, 20 times. How long does each still begin new ones? |
| `heal` | `broken_core.rb` is a core in which payments that share a transaction always fail. 200 buyers pay there, 16 at a time, and try again as the app does. How many see an error, and does everybody pay exactly once? |
| `cost` | What it costs to ask whether a shop has a feature |

It changes switches in the database it runs against and turns them on again at the end.
