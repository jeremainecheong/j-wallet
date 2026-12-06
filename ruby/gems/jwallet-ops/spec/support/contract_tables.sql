-- Tables and columns this gem reads that other PRs create: cases.* from the
-- dispute workflow and the extra recon.exceptions/runs columns from Stripe
-- reconciliation. Specs apply this so they run before those migrations land;
-- every statement is IF NOT EXISTS, so once the real migrations exist they win
-- and the specs run against them. Delete this file when both have merged.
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

ALTER TABLE recon.runs ADD COLUMN IF NOT EXISTS stats JSONB;
ALTER TABLE recon.exceptions ADD COLUMN IF NOT EXISTS source STRING;
ALTER TABLE recon.exceptions ADD COLUMN IF NOT EXISTS internal_id STRING;
ALTER TABLE recon.exceptions ADD COLUMN IF NOT EXISTS stripe_id STRING;
ALTER TABLE recon.exceptions ADD COLUMN IF NOT EXISTS amount_minor INT8;
ALTER TABLE recon.exceptions ADD COLUMN IF NOT EXISTS currency STRING(3);
ALTER TABLE recon.exceptions ADD COLUMN IF NOT EXISTS last_seen_run_id UUID;
ALTER TABLE recon.exceptions ADD COLUMN IF NOT EXISTS last_seen_at TIMESTAMPTZ;
ALTER TABLE recon.exceptions ADD COLUMN IF NOT EXISTS resolution STRING;
ALTER TABLE recon.exceptions ADD COLUMN IF NOT EXISTS resolved_by STRING;
ALTER TABLE recon.exceptions ADD COLUMN IF NOT EXISTS note STRING;
