# 0001. Ruby core and money services; free-threaded Python for read-and-compute

Status: accepted (2026-12-06)

## Context

Two learning goals drive the language choice: Ruby, because Stripe's core is Ruby, and free-threaded
Python (3.14t) and its performance. A free-threaded service only stays free-threaded if every C
extension it imports declares support; one that does not turns the GIL back on at import. On
2026-12-06, `grpcio` relied on the GIL internally, `psycopg-binary` had no `cp314t` wheel, and
`confluent-kafka` had merged but not released free-threading support.

## Decision

- Ruby: `core` (gRPC, the single writer of money tables), `orchestrator` (Temporal workflows),
  `stripe_bridge` (all Stripe calls and webhook intake), `edge_api` (Rails API: REST and GraphQL),
  `webhook_dispatcher` (Karafka).
- Python 3.14t: `recon`, `monitor`, `loadgen`, `stripe_fake`. They depend on pure-Python `psycopg` and nothing that needs gRPC or the Temporal SDK.
- Rails is used only in `edge_api`. `core` and the workers are plain Ruby, so money code has explicit
  transactions and no model callbacks.

## Consequences

- Money logic lives in one language. Python can be rewritten or benchmarked freely without risk to the books.
- Ruby and Python meet only through database tables and Kafka topics with versioned schemas in `proto/`.
- A `projector` (Kafka to `reporting` tables) was planned but is not built; nothing reads such tables yet.
- Ruby has its own global lock (the GVL); `core` is I/O bound on CockroachDB, so Puma threads and fibers suffice.
