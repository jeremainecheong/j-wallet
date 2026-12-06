-- Idempotency records, transactional outbox and Stripe event intake.
USE jwallet;

CREATE TABLE IF NOT EXISTS integration.idempotency_requests (
  actor        STRING NOT NULL,
  operation    STRING NOT NULL,
  idem_key     STRING NOT NULL,
  fingerprint  BYTES NOT NULL,
  status       STRING NOT NULL CHECK (status IN ('IN_PROGRESS', 'DONE')),
  outcome_ref  STRING,
  response     JSONB,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at   TIMESTAMPTZ NOT NULL DEFAULT now() + INTERVAL '30 days',
  PRIMARY KEY (actor, operation, idem_key)
);

-- One row per event, written in the same transaction as the change it
-- describes. A changefeed publishes it to Kafka by the topic column (ADR 0002).
CREATE TABLE IF NOT EXISTS integration.outbox (
  event_id       UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  topic          STRING NOT NULL,
  partition_key  STRING NOT NULL,
  event_type     STRING NOT NULL,
  schema_version INT4 NOT NULL DEFAULT 1,
  payload        JSONB NOT NULL,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Stripe webhooks, stored once by Stripe's event id before any effect is applied.
CREATE TABLE IF NOT EXISTS integration.stripe_events (
  stripe_event_id STRING PRIMARY KEY,
  type            STRING NOT NULL,
  object_id       STRING NOT NULL,
  payload         JSONB NOT NULL,
  received_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  applied_at      TIMESTAMPTZ,
  INDEX stripe_events_by_object (object_id)
);
