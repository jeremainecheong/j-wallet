-- External reconciliation against Stripe (run_type 'stripe_match').
-- Python mirrors Stripe's balance transactions and payouts into recon.* (a cache
-- that saves the sandbox read allocation), matches them to our captures, refunds,
-- transfers and payouts, and keeps one open exception per unexplained item.
-- Nothing here moves money; python_recon only gains SELECT on the money schemas.
USE jwallet;

ALTER TABLE recon.runs ADD COLUMN IF NOT EXISTS stats JSONB;

-- Mirror of Stripe balance transactions. Also read by core, which posts the
-- stripe_pending -> stripe_available settlement journal once per stripe_txn_id
-- when available_on has passed (status is as of the last read and may be stale).
ALTER TABLE recon.stripe_balance_txns ADD COLUMN IF NOT EXISTS net INT8;
ALTER TABLE recon.stripe_balance_txns ADD COLUMN IF NOT EXISTS status STRING;
ALTER TABLE recon.stripe_balance_txns ADD COLUMN IF NOT EXISTS created TIMESTAMPTZ;
ALTER TABLE recon.stripe_balance_txns ADD COLUMN IF NOT EXISTS reporting_category STRING;
ALTER TABLE recon.stripe_balance_txns ADD COLUMN IF NOT EXISTS payment_intent_id STRING;
ALTER TABLE recon.stripe_balance_txns ADD COLUMN IF NOT EXISTS stripe_account STRING NOT NULL DEFAULT 'platform';
CREATE INDEX IF NOT EXISTS stripe_balance_txns_by_created ON recon.stripe_balance_txns (stripe_account, created);
CREATE INDEX IF NOT EXISTS stripe_balance_txns_by_source ON recon.stripe_balance_txns (source_id);
CREATE INDEX IF NOT EXISTS stripe_balance_txns_by_pi ON recon.stripe_balance_txns (payment_intent_id);

-- Mirror of payouts on connected accounts (they use manual payouts, ADR 0006).
CREATE TABLE IF NOT EXISTS recon.stripe_payouts (
  stripe_payout_id    STRING PRIMARY KEY,
  stripe_account      STRING NOT NULL,
  amount              INT8 NOT NULL,
  currency            STRING(3) NOT NULL,
  status              STRING NOT NULL,
  arrival_date        TIMESTAMPTZ,
  created             TIMESTAMPTZ NOT NULL,
  failure_code        STRING,
  balance_transaction STRING,
  mirrored_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX stripe_payouts_by_created (stripe_account, created)
);

-- Which time range of each Stripe list is already mirrored: [synced_from, synced_through).
-- stream is e.g. 'balance_transactions:platform' or 'payouts:acct_123'.
CREATE TABLE IF NOT EXISTS recon.stripe_sync_cursors (
  stream         STRING PRIMARY KEY,
  synced_from    TIMESTAMPTZ NOT NULL,
  synced_through TIMESTAMPTZ NOT NULL,
  updated_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Exceptions live across runs: one open row per (source, reference), refreshed by
-- each run that still sees it. Recon closes a row only with resolution
-- 'matched_later'; people set owner, note and their own resolution.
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
-- Ledger integrity rows have no source, and NULLs never conflict, so they are unaffected.
CREATE UNIQUE INDEX IF NOT EXISTS exceptions_one_open
  ON recon.exceptions (source, reference) WHERE resolved_at IS NULL;
CREATE INDEX IF NOT EXISTS exceptions_open_by_age ON recon.exceptions (resolved_at, opened_at);

ALTER TABLE recon.matches ADD COLUMN IF NOT EXISTS source STRING;
ALTER TABLE recon.matches ADD COLUMN IF NOT EXISTS internal_id STRING;
ALTER TABLE recon.matches ADD COLUMN IF NOT EXISTS stripe_id STRING;

GRANT SELECT ON recon.stripe_balance_txns, recon.stripe_payouts TO ruby_core;

-- Recon reads captures, refunds and payouts. Read only: ADR 0003 still holds.
GRANT USAGE ON SCHEMA payments, funds TO python_recon;
GRANT SELECT ON ALL TABLES IN SCHEMA payments, funds TO python_recon;
ALTER DEFAULT PRIVILEGES IN SCHEMA payments, funds GRANT SELECT ON TABLES TO python_recon;
