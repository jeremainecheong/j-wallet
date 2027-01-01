# <picture><source media="(prefers-color-scheme: dark)" srcset="../../../docs/images/icons/trendingup-dark.svg"><img src="../../../docs/images/icons/trendingup-light.svg" width="26" alt=""></picture> jwallet_loadgen

Load and chaos harness: drives core over gRPC from many threads on free-threaded Python, then reconciles every
balance against the ledger and voids the run if anything was lost or doubled. Pure Python (h2 for HTTP/2, a
small protobuf encoder) so the GIL stays off. Usage and how to read the report: test/load/README.md.

- `grpc_h2.py`: unary gRPC over cleartext HTTP/2, one connection per thread, `send_and_drop` for lost responses
- `proto.py`: the core messages, encoded by field number
- `core.py`: typed calls, outcome classes (committed, declined, unknown, failed), retry with the same key
- `scenarios.py`: load shapes and the balances each implies; `runner.py`: threads, resolution, verification
- `edge.py`: customer and merchant latency over HTTP; `webhook_lag.py`: time from commit to webhook; `targets.py`: latency targets
- `nemesis.py`: the faults `torture` injects; `verdict.py`: checks its answers; `regions.py`: loss of whole regions (test/regions)
- `verify.py`: read-only ledger checks; `probe.py`: does this interpreter run threads in parallel?
