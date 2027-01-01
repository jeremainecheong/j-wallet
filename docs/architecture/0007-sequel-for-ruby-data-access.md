# 0007. Sequel for data access in Ruby

Status: accepted (2026-12-06)

## Context

Core is plain Ruby (ADR 0001) and owns every money table. Its database code needs explicit
transactions, row locks in a chosen order, and a way to run a whole transaction again when
CockroachDB reports a serialization conflict (SQLSTATE 40001).

## Decision

- The Ruby services use Sequel's dataset API with the `pg` driver. No Sequel models.
- `Jwallet::Shared::Db.transaction` wraps `Sequel::Database#transaction` and retries the whole
  block with jittered backoff on `Sequel::SerializationFailure`. It refuses to run inside another
  transaction, because a retry there cannot work.
- Code that must commit with its caller (`Ledger.post`, `Idempotency.run`, `Outbox.append`)
  requires an open transaction instead of opening one.
- `edge_api` keeps ActiveRecord, since it is a Rails app that reads through core's gRPC API rather
  than writing money tables.

## Consequences

- Every query is visible at its call site; nothing runs from a callback.
- Sequel's `for_update`, `insert_conflict` and `returning` map directly onto the CockroachDB features
  the ledger relies on.
