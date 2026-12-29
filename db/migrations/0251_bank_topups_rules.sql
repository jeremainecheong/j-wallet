-- Rules on the columns 0250 added, what wallets owe, and automatic top-ups.
USE jwallet;

ALTER TABLE wallet.topups DROP CONSTRAINT IF EXISTS check_status;
-- RETURNED: the money was on its way, or had arrived, and went back.
ALTER TABLE wallet.topups ADD CONSTRAINT IF NOT EXISTS topups_status CHECK (status IN ('PENDING', 'SUCCEEDED', 'FAILED', 'RETURNED'));
ALTER TABLE wallet.topups ADD CONSTRAINT IF NOT EXISTS topups_method CHECK (
  (method = 'CARD' AND bank_account_id IS NULL AND advanced = 0 AND NOT auto) OR (method = 'BANK' AND bank_account_id IS NOT NULL));
ALTER TABLE wallet.topups ADD CONSTRAINT IF NOT EXISTS topups_advanced CHECK (advanced BETWEEN 0 AND amount AND shortfall BETWEEN 0 AND amount);

CREATE INDEX IF NOT EXISTS topups_in_flight ON wallet.topups (wallet_id) STORING (amount, advanced) WHERE status = 'PENDING';
CREATE INDEX IF NOT EXISTS topups_returned ON wallet.topups (wallet_id, returned_at) WHERE status = 'RETURNED';
CREATE INDEX IF NOT EXISTS topups_by_bank_account ON wallet.topups (bank_account_id)
  STORING (wallet_id, status, advanced, returned_at) WHERE bank_account_id IS NOT NULL;

-- What a wallet owes J-Wallet: the total of its "owed" ledger account, kept
-- here so that one row lock orders collecting it. Rows stay at zero once paid.
CREATE TABLE IF NOT EXISTS wallet.debts (
  wallet_id  UUID PRIMARY KEY REFERENCES wallet.wallets (id),
  amount     INT8 NOT NULL CHECK (amount >= 0),
  currency   STRING(3) NOT NULL,
  since      TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX debts_open (since) WHERE amount > 0
);

-- "When my balance drops below threshold, add amount from this account."
CREATE TABLE IF NOT EXISTS wallet.auto_topups (
  wallet_id       UUID PRIMARY KEY REFERENCES wallet.wallets (id),
  bank_account_id UUID NOT NULL REFERENCES identity.bank_accounts (id),
  threshold       INT8 NOT NULL CHECK (threshold > 0),
  amount          INT8 NOT NULL CHECK (amount > 0),
  monthly_cap     INT8 NOT NULL,
  currency        STRING(3) NOT NULL,
  status          STRING NOT NULL DEFAULT 'ON' CHECK (status IN ('ON', 'PAUSED', 'OFF')),
  paused_reason   STRING,
  -- The last time the rule fired or was skipped, and why it was skipped.
  last_run_at     TIMESTAMPTZ,
  skipped_reason  STRING,
  agreed_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (monthly_cap >= amount),
  INDEX auto_topups_on (last_run_at) WHERE status = 'ON'
);

GRANT SELECT ON identity.bank_accounts, wallet.topups TO mailer;

CREATE VIEW IF NOT EXISTS monitoring.bank_topups AS
  SELECT status, amount, advanced, currency, created_at, accepted_at, expected_on, completed_at, returned_at, shortfall
    FROM wallet.topups WHERE method = 'BANK';
CREATE VIEW IF NOT EXISTS monitoring.wallet_debts AS SELECT amount, currency, since FROM wallet.debts WHERE amount > 0;
GRANT USAGE ON SCHEMA wallet TO monitor;
GRANT SELECT ON monitoring.bank_topups, monitoring.wallet_debts TO monitor;
