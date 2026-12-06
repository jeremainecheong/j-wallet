-- Reconciliation. Ruby enqueues runs and mirrors Stripe balance transactions;
-- Python claims runs with SKIP LOCKED and writes matches and exceptions (ADR 0004).
USE jwallet;

CREATE TABLE IF NOT EXISTS recon.runs (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  run_type         STRING NOT NULL CHECK (run_type IN ('stripe_match', 'ledger_integrity', 'payout_statement')),
  window_start     TIMESTAMPTZ,
  window_end       TIMESTAMPTZ,
  idempotency_key  STRING NOT NULL UNIQUE,
  status           STRING NOT NULL DEFAULT 'QUEUED' CHECK (status IN ('QUEUED', 'CLAIMED', 'DONE', 'FAILED')),
  claimed_by       STRING,
  claimed_at       TIMESTAMPTZ,
  finished_at      TIMESTAMPTZ,
  error            STRING,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX runs_queue (status, created_at)
);

CREATE TABLE IF NOT EXISTS recon.stripe_balance_txns (
  stripe_txn_id  STRING PRIMARY KEY,
  type           STRING NOT NULL,
  source_id      STRING,
  amount         INT8 NOT NULL,
  fee            INT8 NOT NULL,
  currency       STRING(3) NOT NULL,
  available_on   TIMESTAMPTZ NOT NULL,
  our_reference  STRING,
  mirrored_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS recon.matches (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  run_id         UUID NOT NULL REFERENCES recon.runs (id),
  journal_id     UUID,
  stripe_txn_id  STRING REFERENCES recon.stripe_balance_txns (stripe_txn_id),
  result         STRING NOT NULL CHECK (result IN ('matched', 'amount_mismatch')),
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Never auto-corrected: every exception has an owner and an age.
CREATE TABLE IF NOT EXISTS recon.exceptions (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  run_id       UUID NOT NULL REFERENCES recon.runs (id),
  kind         STRING NOT NULL CHECK (kind IN ('missing_internal', 'missing_external', 'mismatch', 'drift')),
  reference    STRING NOT NULL,
  detail       JSONB,
  owner        STRING NOT NULL DEFAULT 'unassigned',
  opened_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  resolved_at  TIMESTAMPTZ
);
