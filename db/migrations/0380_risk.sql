-- Fraud checks. Core scores every payment, top-up, transfer and payout before
-- money moves (ruby/core/packs/risk) and keeps the answer here with the facts
-- it was based on, so staff can read why and a new rule can be tried on the past.
USE jwallet;

CREATE SCHEMA IF NOT EXISTS risk;
GRANT ALL ON SCHEMA risk TO ruby_core;
GRANT USAGE ON SCHEMA risk TO ops_reader;
ALTER DEFAULT PRIVILEGES IN SCHEMA risk GRANT ALL ON TABLES TO ruby_core;
ALTER DEFAULT PRIVILEGES IN SCHEMA risk GRANT SELECT ON TABLES TO ops_reader;

-- One check. The id comes from the request's idempotency key, so asking again
-- with the same key is one check, not two.
CREATE TABLE IF NOT EXISTS risk.assessments (
  id              UUID PRIMARY KEY,
  operation       STRING NOT NULL CHECK (operation IN ('card_payment', 'wallet_payment', 'top_up', 'transfer', 'payout')),
  action          STRING NOT NULL CHECK (action IN ('ALLOW', 'HOLD', 'BLOCK')),
  -- false when core only watches (RISK_MODE=observe) and nothing was stopped.
  enforced        BOOL NOT NULL,
  -- true when the facts could not be read in time and the simple limits decided.
  degraded        BOOL NOT NULL DEFAULT false,
  score           INT2 NOT NULL CHECK (score BETWEEN 0 AND 100),
  -- [{"rule", "points", "text"}], worst first. The text is for staff.
  reasons         JSONB NOT NULL DEFAULT '[]',
  signals         JSONB NOT NULL DEFAULT '{}',
  amount          INT8 NOT NULL,
  currency        STRING(3) NOT NULL,
  -- NULL for a guest, and for a payout.
  buyer_id        UUID,
  merchant_id     UUID,
  -- Who receives a transfer.
  counterparty_id UUID,
  order_id        UUID,
  -- The payment attempt, payment, transfer, top-up or payout it became.
  reference_id    UUID,
  card_key        STRING,
  -- Where it came from, as keyed hashes made by edge_api. Not addresses.
  address_key     STRING,
  device_key      STRING,
  -- What became of it later, when that says something about the next one.
  outcome         STRING CHECK (outcome IN ('DECLINED', 'DISPUTED')),
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  -- Read for every check, so each holds all that a check wants to know. Rows
  -- are written in batches after the payment; reading is what somebody waits for.
  INDEX assessments_by_buyer (buyer_id, created_at DESC)
    STORING (operation, action, enforced, outcome, amount, counterparty_id, card_key) WHERE buyer_id IS NOT NULL,
  INDEX assessments_by_merchant (merchant_id, created_at DESC)
    STORING (operation, action, enforced, outcome, amount, buyer_id, counterparty_id, card_key) WHERE merchant_id IS NOT NULL,
  INDEX assessments_by_recipient (counterparty_id, created_at DESC)
    STORING (operation, action, enforced, outcome, amount, buyer_id, card_key) WHERE counterparty_id IS NOT NULL,
  INDEX assessments_by_address (address_key, created_at DESC)
    STORING (operation, action, enforced, outcome, amount, buyer_id, counterparty_id, card_key) WHERE address_key IS NOT NULL,
  INDEX assessments_by_device (device_key, created_at DESC)
    STORING (operation, action, enforced, outcome, amount, buyer_id, counterparty_id, card_key) WHERE device_key IS NOT NULL,
  INDEX assessments_by_reference (reference_id) WHERE reference_id IS NOT NULL,
  INDEX assessments_by_order (order_id) WHERE order_id IS NOT NULL,
  INDEX assessments_stopped (created_at DESC) WHERE action <> 'ALLOW',
  INDEX assessments_by_time (operation, created_at DESC)
);

-- "Have they sent to this person before?" is asked before every transfer.
CREATE INDEX IF NOT EXISTS transfers_by_pair ON wallet.transfers (from_wallet_id, to_wallet_id);

-- Browsers a buyer has signed in from.
CREATE TABLE IF NOT EXISTS risk.devices (
  buyer_id      UUID NOT NULL,
  device_key    STRING NOT NULL,
  first_seen_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  last_seen_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (buyer_id, device_key)
);

-- Something for a person to look at.
CREATE TABLE IF NOT EXISTS risk.reviews (
  id             UUID PRIMARY KEY,
  assessment_id  UUID NOT NULL,
  operation      STRING NOT NULL,
  -- What a decision covers, e.g. transfer:<buyer>:<recipient>. One open review each.
  subject        STRING NOT NULL,
  -- WAITING: a card payment on its way, nothing to decide until the card is charged.
  -- OPEN -> APPROVED | DECLINED by staff, or CLOSED when events overtook it.
  status         STRING NOT NULL CHECK (status IN ('WAITING', 'OPEN', 'APPROVED', 'DECLINED', 'CLOSED')),
  score          INT2 NOT NULL,
  reasons        JSONB NOT NULL,
  amount         INT8 NOT NULL,
  currency       STRING(3) NOT NULL,
  buyer_id       UUID,
  merchant_id    UUID,
  counterparty_id UUID,
  order_id       UUID,
  reference_id   UUID,
  -- The shop's money kept back meanwhile (payments only).
  hold_id        UUID,
  -- How often the same thing was tried while it waited.
  tries          INT8 NOT NULL DEFAULT 1,
  decided_by     STRING,
  decided_at     TIMESTAMPTZ,
  note           STRING NOT NULL DEFAULT '',
  -- An approval of something that was stopped lets it through once, up to the
  -- amount, until this time.
  pass_until     TIMESTAMPTZ,
  pass_used_at   TIMESTAMPTZ,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX reviews_by_status (status, created_at),
  INDEX reviews_by_subject (subject, created_at DESC),
  INDEX reviews_by_merchant (merchant_id, created_at DESC) WHERE merchant_id IS NOT NULL,
  INDEX reviews_by_order (order_id) WHERE order_id IS NOT NULL,
  INDEX reviews_by_reference (reference_id) WHERE reference_id IS NOT NULL
);
CREATE UNIQUE INDEX IF NOT EXISTS reviews_one_open ON risk.reviews (subject) WHERE status IN ('WAITING', 'OPEN');

-- People, cards, addresses and shops that are always stopped or always
-- trusted. merchant_id: the shop whose list it is, NULL for everybody's.
CREATE TABLE IF NOT EXISTS risk.entries (
  id          UUID PRIMARY KEY,
  merchant_id UUID,
  kind        STRING NOT NULL CHECK (kind IN ('buyer', 'merchant', 'card', 'address', 'device')),
  value       STRING NOT NULL,
  treatment   STRING NOT NULL CHECK (treatment IN ('BLOCK', 'TRUST')),
  note        STRING NOT NULL DEFAULT '',
  created_by  STRING NOT NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  removed_by  STRING,
  removed_at  TIMESTAMPTZ,
  INDEX entries_by_value (value) WHERE removed_at IS NULL,
  INDEX entries_by_merchant (merchant_id, created_at DESC)
);

-- Rules staff add to the built-in ones.
CREATE TABLE IF NOT EXISTS risk.rules (
  id          UUID PRIMARY KEY,
  name        STRING NOT NULL,
  operation   STRING NOT NULL,
  -- [{"signal", "op", "value"}], all of which must hold.
  conditions  JSONB NOT NULL,
  action      STRING NOT NULL CHECK (action IN ('ALLOW', 'HOLD', 'BLOCK')),
  created_by  STRING NOT NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  removed_by  STRING,
  removed_at  TIMESTAMPTZ
);

-- How careful a shop wants to be with payments to it.
CREATE TABLE IF NOT EXISTS risk.shop_settings (
  merchant_id UUID PRIMARY KEY,
  strictness  STRING NOT NULL DEFAULT 'STANDARD' CHECK (strictness IN ('RELAXED', 'STANDARD', 'STRICT')),
  -- Guests must sign in to pay more than this by card. NULL for no limit.
  guest_limit INT8 CHECK (guest_limit > 0),
  updated_by  STRING,
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- For the money monitor: counts and ages, nobody's details.
CREATE VIEW IF NOT EXISTS monitoring.risk_reviews AS
  SELECT operation, status, amount, currency, created_at, decided_at FROM risk.reviews;
CREATE VIEW IF NOT EXISTS monitoring.risk_assessments AS
  SELECT operation, action, enforced, degraded, score, created_at FROM risk.assessments;
GRANT USAGE ON SCHEMA risk TO monitor;
GRANT SELECT ON monitoring.risk_reviews, monitoring.risk_assessments TO monitor;
