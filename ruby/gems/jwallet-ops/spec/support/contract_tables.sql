-- Tables this gem reads that the dispute workflow PR creates (cases.*). Specs
-- apply this so they run before that migration lands; every statement is IF
-- NOT EXISTS, so once the real migration exists it wins and the specs run
-- against it. Delete this file when the dispute workflow has merged.
USE jwallet;

CREATE TABLE IF NOT EXISTS cases.disputes (
  id                       UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  stripe_dispute_id        STRING NOT NULL UNIQUE,
  stripe_charge_id         STRING,
  stripe_payment_intent_id STRING,
  payment_id               UUID,
  merchant_id              UUID,
  amount                   INT8 NOT NULL,
  currency                 STRING(3) NOT NULL,
  reason                   STRING,
  status                   STRING NOT NULL,
  disposition              STRING,
  evidence                 JSONB,
  evidence_submitted_at    TIMESTAMPTZ,
  evidence_due_by          TIMESTAMPTZ,
  opened_at                TIMESTAMPTZ NOT NULL DEFAULT now(),
  closed_at                TIMESTAMPTZ,
  updated_at               TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS cases.dispute_events (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  dispute_id      UUID NOT NULL,
  kind            STRING NOT NULL,
  from_status     STRING,
  to_status       STRING,
  actor           STRING,
  stripe_event_id STRING,
  detail          JSONB,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS cases.dispute_movements (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  dispute_id UUID NOT NULL,
  kind       STRING NOT NULL,
  amount     INT8 NOT NULL,
  currency   STRING(3) NOT NULL,
  journal_id UUID,
  hold_id    UUID,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
