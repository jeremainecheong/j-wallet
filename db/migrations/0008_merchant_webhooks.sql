-- Merchant webhooks: where each merchant wants events, one delivery row per
-- (event, endpoint), and one attempt row per HTTP request. A delivery is a
-- separate fact from the business event it reports: the event is final when
-- its transaction commits, deliveries may fail, repeat or be resent.
USE jwallet;

CREATE TABLE IF NOT EXISTS integration.merchant_webhook_endpoints (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id    UUID NOT NULL REFERENCES onboarding.merchants (id),
  url            STRING NOT NULL,
  -- HMAC-SHA256 signing secret, shown to the merchant once at creation.
  -- Local and demo only; a real deployment would keep a reference to a
  -- secrets manager here instead.
  secret         STRING NOT NULL,
  -- Event types to send, or '*' for all.
  enabled_events STRING[] NOT NULL DEFAULT ARRAY['*'],
  status         STRING NOT NULL DEFAULT 'ENABLED' CHECK (status IN ('ENABLED', 'DISABLED')),
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX merchant_webhook_endpoints_by_merchant (merchant_id)
);

CREATE TABLE IF NOT EXISTS integration.merchant_webhook_deliveries (
  event_id             UUID NOT NULL,
  endpoint_id          UUID NOT NULL REFERENCES integration.merchant_webhook_endpoints (id),
  merchant_id          UUID NOT NULL,
  event_type           STRING NOT NULL,
  -- The exact JSON body sent on every attempt, so a resend is byte-identical
  -- apart from the signature timestamp.
  body                 STRING NOT NULL,
  status               STRING NOT NULL DEFAULT 'PENDING'
                       CHECK (status IN ('PENDING', 'SUCCEEDED', 'FAILED', 'CANCELLED')),
  -- Number of attempts claimed so far. Also the fencing token: a worker may
  -- only record the outcome of the attempt whose number it claimed.
  attempts             INT4 NOT NULL DEFAULT 0,
  -- When a worker may next claim it. A claim pushes it forward by a lease,
  -- so a crashed worker's delivery is picked up again later.
  next_attempt_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  -- What started the pending attempt: the retry schedule or a resend.
  pending_trigger      STRING NOT NULL DEFAULT 'AUTOMATIC' CHECK (pending_trigger IN ('AUTOMATIC', 'RESEND')),
  last_attempt_at      TIMESTAMPTZ,
  last_response_status INT4,
  last_error           STRING,
  delivered_at         TIMESTAMPTZ,
  created_at           TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (event_id, endpoint_id),
  INDEX merchant_webhook_deliveries_due (status, next_attempt_at),
  INDEX merchant_webhook_deliveries_by_endpoint (endpoint_id, created_at)
);

CREATE TABLE IF NOT EXISTS integration.merchant_webhook_attempts (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  event_id        UUID NOT NULL,
  endpoint_id     UUID NOT NULL,
  attempt         INT4 NOT NULL,
  trigger         STRING NOT NULL CHECK (trigger IN ('AUTOMATIC', 'RESEND')),
  outcome         STRING NOT NULL CHECK (outcome IN ('SUCCEEDED', 'FAILED')),
  response_status INT4,
  -- First 1 KB of the response body, or the network error.
  response_body   STRING,
  error           STRING,
  started_at      TIMESTAMPTZ NOT NULL,
  duration_ms     INT4 NOT NULL,
  UNIQUE (event_id, endpoint_id, attempt),
  FOREIGN KEY (event_id, endpoint_id) REFERENCES integration.merchant_webhook_deliveries (event_id, endpoint_id)
);

-- The dispatcher reads the outbox and owns only its own tables.
CREATE USER IF NOT EXISTS webhook_dispatcher;
GRANT CONNECT ON DATABASE jwallet TO webhook_dispatcher;
GRANT USAGE ON SCHEMA integration TO webhook_dispatcher;
GRANT SELECT ON integration.outbox TO webhook_dispatcher;
GRANT SELECT, INSERT, UPDATE ON integration.merchant_webhook_endpoints, integration.merchant_webhook_deliveries,
  integration.merchant_webhook_attempts TO webhook_dispatcher;
