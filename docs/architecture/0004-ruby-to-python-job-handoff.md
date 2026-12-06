# 0004. Ruby workflows hand jobs to Python through recon.runs and SKIP LOCKED

Status: accepted (2026-12-06)

## Context

Reconciliation is scheduled by Temporal workflows in Ruby, but the Python services must not depend
on the Temporal SDK (ADR 0001).

## Decision

- A Ruby activity inserts a row into `recon.runs` with a unique `idempotency_key`, so a retried activity
  cannot enqueue a run twice.
- Python workers claim runs with `UPDATE ... WHERE id = (SELECT ... FOR UPDATE SKIP LOCKED)`, process
  them with a thread pool, write results, and mark the run `DONE` or `FAILED` with the error.
- The workflow polls the run's status with backoff (or waits for a completion event on Kafka).

## Consequences

- Any number of Python workers can run; each run is claimed by exactly one.
- A worker that dies after claiming leaves a `CLAIMED` run; a sweeper re-queues runs claimed longer
  ago than their timeout (added with the first long-running job).
