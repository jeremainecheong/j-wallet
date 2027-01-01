# 0002. Transactional outbox published through CockroachDB changefeeds

Status: accepted (2026-12-06)

## Context

A committed change must reach Kafka consumers even if the process that made it crashes right after
commit. A stream-processing engine was considered and dropped,
as nothing needed one. Since 2027-01-01 fraud patterns do ([0028](0028-fraud-across-payments.md)).

## Decision

- Every change that others must learn about writes a row to `integration.outbox` in the same transaction.
- One changefeed per Kafka topic, each a CDC query over the outbox filtered by its `topic` column
  (`db/changefeeds`), with `key_column = 'partition_key'` so all events for one entity land on one
  partition in order.
- What each event contains is fixed and checked ([0026](0026-events-have-fixed-shapes.md)).
- Consumers are plain idempotent services that deduplicate on `event_id`.

## Consequences

- Delivery is at least once; consumers must tolerate duplicates.
- Licensing: since late 2024 self-hosted CockroachDB ships under one Enterprise licence. A single node
  started with `start-single-node` needs no key (verified locally: changefeeds to Kafka run). A
  multi-node cluster needs a free "Enterprise Free" key (organisations under $10M revenue), renewed
  yearly, with telemetry left on. Without one a cluster works for seven days, then takes only five
  transactions at a time (checked 2026-12-29, docs.cockroachlabs.com, "Licensing FAQs"; a cluster of three
  says the same date in its own notices). Set it with
  `SET CLUSTER SETTING cluster.organization = '...'; SET CLUSTER SETTING enterprise.license = '...'`.
- If that dependency becomes unwelcome, a small polling relay in Ruby can replace the changefeeds
  without changing the outbox table or consumers.
