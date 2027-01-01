# fraud_watch

Detects fraud patterns across many payments in real time. A [Flink](https://flink.apache.org) job in Python: it reads every fraud
check of a card payment or transfer from Kafka and writes its findings back. Design and patterns: [ADR
0028](../../docs/architecture/0028-fraud-across-payments.md).

| File | Contents |
| --- | --- |
| `src/fraud_watch/checks.py` | Reads one message. Anything that is not a check is counted and skipped |
| `src/fraud_watch/patterns.py` | The patterns, in plain Python. Start here |
| `src/fraud_watch/job.py` | Runs them in Flink: Kafka input, state, checkpoints, Kafka output |
| `src/fraud_watch/replay.py` | Runs them on historical data, for `ruby/core/bin/risk-replay --watch` |
| `flink-conf.yaml`, `bin/` | Flink's settings, and the start scripts for its two processes |

```sh
make demo                      # includes it, unless FRAUD_WATCH=0
make stack FRAUD_WATCH=1
uv run pytest                  # unit tests, in this folder; needs no Flink or Kafka
make fraud-drill               # kills Flink and Kafka during simulated fraud, and counts the cases detected
```

Flink's web UI is at http://localhost:8082, on this machine only.

It is a separate project from `python/packages`, because Flink's Python runs on 3.12 and the other packages on 3.14.

## Adding a pattern

1. In `patterns.py`, write a function that returns the keys a check belongs to, and a `Step` with the logic for each key. Store
   data by id and evaluate the step's full state each time, so that order and duplicates do not matter. The tests shuffle and
   repeat every pattern (`tests/test_patterns.py`).
2. Add a `Stage` to `PATTERNS`. Its name is part of the checkpoint. If you change the state of an existing step, raise `MEMORY` in
   `job.py`.
3. In core, `Risk::Findings` turns it into a signal and `rules.rb` gives it a score. In `web/lib/ops/risk.ts`, add its
   description.
4. Run `ruby/core/bin/risk-replay --places --watch` on a demo database to see how many legitimate customers it would have blocked.
