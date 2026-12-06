# Concurrency specs

Run against a real CockroachDB (`make up && make migrate`). These land in phase 1:

1. Two $80 captures race for a $100 wallet: exactly one succeeds.
2. Two $50 refunds race on an $80 capture: exactly one completes.
3. P2P transfers in both directions between the same two wallets never deadlock or overdraw.
