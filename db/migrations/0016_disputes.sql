-- Disputes (chargebacks). A dispute is a case with its own evidence, deadline
-- and disposition. Its financial effects (the hold on the merchant, Stripe's
-- withdrawal and fee, reinstatement on a win, the loss) are separate rows in
-- dispute_movements, each linked to its own ledger journal. The original
-- payment and its journal are never changed.
USE jwallet;

CREATE TABLE IF NOT EXISTS cases.disputes (
  id                       UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  stripe_dispute_id        STRING NOT NULL UNIQUE,
  stripe_charge_id         STRING NOT NULL,
  stripe_payment_intent_id STRING,
  -- The card payment it challenges (payments.payments), when core knows it.
  -- No foreign key: the payments module owns that table.
  payment_id               UUID,
  merchant_id              UUID REFERENCES onboarding.merchants (id),
  amount                   INT8 NOT NULL CHECK (amount > 0),
  currency                 STRING(3) NOT NULL,
  reason                   STRING NOT NULL,
  -- Stripe's dispute status, upper-cased.
  status                   STRING NOT NULL CHECK (status IN (
                             'WARNING_NEEDS_RESPONSE', 'WARNING_UNDER_REVIEW', 'WARNING_CLOSED',
                             'NEEDS_RESPONSE', 'UNDER_REVIEW', 'WON', 'LOST')),
  -- How the case ended; NULL while open. ACCEPTED = the merchant conceded.
  disposition              STRING CHECK (disposition IN ('WON', 'LOST', 'ACCEPTED', 'WARNING_CLOSED')),
  -- Draft evidence, Stripe's evidence field names to values.
  evidence                 JSONB NOT NULL DEFAULT '{}',
  evidence_submitted_at    TIMESTAMPTZ,
  evidence_due_by          TIMESTAMPTZ,
  -- Stripe's last dispute object, for support and reconciliation.
  stripe_object            JSONB NOT NULL DEFAULT '{}',
  opened_at                TIMESTAMPTZ NOT NULL DEFAULT now(),
  closed_at                TIMESTAMPTZ,
  updated_at               TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX disputes_by_merchant (merchant_id, opened_at),
  INDEX disputes_by_status (status, evidence_due_by),
  INDEX disputes_by_payment (payment_id)
);

-- The case timeline: every status change, evidence save, submission and
-- deadline, by whom. A Stripe event is applied at most once per dispute.
CREATE TABLE IF NOT EXISTS cases.dispute_events (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  dispute_id      UUID NOT NULL REFERENCES cases.disputes (id),
  kind            STRING NOT NULL,
  from_status     STRING,
  to_status       STRING,
  actor           STRING NOT NULL,
  stripe_event_id STRING,
  detail          JSONB NOT NULL DEFAULT '{}',
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX dispute_events_by_dispute (dispute_id, created_at),
  UNIQUE INDEX dispute_events_one_per_stripe_event (dispute_id, stripe_event_id) WHERE stripe_event_id IS NOT NULL
);

-- Each financial effect of a dispute, at most once per kind.
--   HOLD          merchant funds -> merchant held (funds.holds row hold_id)
--   WITHDRAWAL    Stripe debits the disputed amount from the platform
--   FEE           Stripe's dispute fee, passed on to the merchant
--   REINSTATEMENT Stripe returns the disputed amount (won)
--   HOLD_RELEASE  merchant held -> back to the merchant (won)
--   LOSS          merchant held -> covers the withdrawal (lost or accepted)
CREATE TABLE IF NOT EXISTS cases.dispute_movements (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  dispute_id UUID NOT NULL REFERENCES cases.disputes (id),
  kind       STRING NOT NULL CHECK (kind IN ('HOLD', 'WITHDRAWAL', 'FEE', 'REINSTATEMENT', 'HOLD_RELEASE', 'LOSS')),
  amount     INT8 NOT NULL CHECK (amount > 0),
  currency   STRING(3) NOT NULL,
  journal_id UUID NOT NULL UNIQUE REFERENCES ledger.journals (id),
  hold_id    UUID,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (dispute_id, kind)
);
