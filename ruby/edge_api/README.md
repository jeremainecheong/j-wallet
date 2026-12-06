# edge_api

Rails (API mode) front door, generated in phase 2 with `rails new edge_api --api --skip-active-record`.

- `app/controllers/v1/`: merchant REST Orders API (orders, captures, refunds), documented in `openapi/orders.v1.yaml`.
- `app/graphql/`: buyer checkout schema (`graphql-ruby`).
- `app/middleware/`: `Idempotency-Key` handling, API versioning, Redis rate limits.

It calls `core` over gRPC and never writes money tables.
