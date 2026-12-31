# fraud_watch

Finds fraud that shows only across many payments, while it happens. A [Flink](https://flink.apache.org) job in Python: it reads every fraud check of a card payment
or transfer from Kafka and writes what it finds back. Why it exists and what it looks for: [ADR 0028](../../docs/architecture/0028-fraud-across-payments.md).

| File | What is there |
| --- | --- |
| `src/fraud_watch/checks.py` | Reads one message. Anything that is not a check is counted and skipped |
| `src/fraud_watch/patterns.py` | The patterns, in plain Python. Start here |
| `src/fraud_watch/job.py` | Runs them in Flink: Kafka in, memory, checkpoints, Kafka out |
| `src/fraud_watch/replay.py` | Runs them on history, for `ruby/core/bin/risk-replay --watch` |
| `flink-conf.yaml`, `bin/` | Flink's settings, and how its two processes start |

```sh
make demo                      # with it, unless FRAUD_WATCH=0
make stack FRAUD_WATCH=1
uv run pytest                  # here; needs no Flink and no Kafka
make fraud-drill               # kills Flink and Kafka while hidden thieves are at work, and counts who is found
```

Flink's own page is at http://localhost:8082, on this machine only.

It is a project of its own beside `python/packages`, because Flink's Python runs on 3.12 and the rest here on 3.14.

## Adding a pattern

1. In `patterns.py`, write a function that says which keys a check belongs to, and a `Step` with what to do there. Keep things by id and judge everything
   the step knows each time, so that order and repeats do not matter. The tests shuffle and repeat every pattern (`tests/test_patterns.py`).
2. Add a `Stage` to `PATTERNS`. Its name is part of the checkpoint. If you change what an existing step remembers, raise `MEMORY` in `job.py`.
3. In core: `Risk::Findings` turns it into a fact, `rules.rb` gives it points. In `web/lib/ops/risk.ts` it gets words.
4. Run `ruby/core/bin/risk-replay --places --watch` on a demo database: how many honest people would it have stopped?
