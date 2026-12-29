-- Top-ups from a bank account. Bank money takes days
-- and can come back, so a top-up records what the wallet was given ahead of
-- it, and a wallet can owe money when a payment comes back after it was spent.
USE jwallet;

CREATE TABLE IF NOT EXISTS identity.bank_accounts (
  id                       UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  buyer_id                 UUID NOT NULL REFERENCES identity.buyer_accounts (buyer_id),
  stripe_payment_method_id STRING NOT NULL UNIQUE,
  bank_name                STRING NOT NULL,
  last4                    STRING NOT NULL,
  account_type             STRING NOT NULL CHECK (account_type IN ('checking', 'savings')),
  -- Stripe's id for the account itself: the same for everyone who links it.
  fingerprint              STRING NOT NULL,
  -- BLOCKED: the bank told us never to debit it again.
  status                   STRING NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE', 'BLOCKED')),
  blocked_reason           STRING,
  -- When the buyer agreed that J-Wallet may take the top-ups they ask for.
  agreed_at                TIMESTAMPTZ NOT NULL DEFAULT now(),
  created_at               TIMESTAMPTZ NOT NULL DEFAULT now(),
  removed_at               TIMESTAMPTZ,
  INDEX bank_accounts_by_buyer (buyer_id) WHERE removed_at IS NULL,
  INDEX bank_accounts_by_fingerprint (fingerprint)
);

ALTER TABLE payments.payment_attempts DROP CONSTRAINT IF EXISTS check_method;
ALTER TABLE payments.payment_attempts DROP CONSTRAINT IF EXISTS check_status;
ALTER TABLE payments.payment_attempts ADD CONSTRAINT IF NOT EXISTS payment_attempts_method CHECK (method IN ('CARD', 'BANK'));
-- PROCESSING: the bank payment is on its way and may still come back.
ALTER TABLE payments.payment_attempts ADD CONSTRAINT IF NOT EXISTS payment_attempts_status CHECK (status IN (
  'PENDING', 'REQUIRES_ACTION', 'PROCESSING', 'AUTHORIZED', 'CAPTURE_REQUESTED', 'CANCEL_REQUESTED', 'CAPTURED',
  'DECLINED', 'FAILED', 'CANCELED', 'UNKNOWN'));

ALTER TABLE wallet.topups ADD COLUMN IF NOT EXISTS method STRING NOT NULL DEFAULT 'CARD';
ALTER TABLE wallet.topups ADD COLUMN IF NOT EXISTS bank_account_id UUID REFERENCES identity.bank_accounts (id);
ALTER TABLE wallet.topups ADD COLUMN IF NOT EXISTS auto BOOL NOT NULL DEFAULT false;
-- When Stripe sent the debit to the bank, and when the money should arrive.
ALTER TABLE wallet.topups ADD COLUMN IF NOT EXISTS accepted_at TIMESTAMPTZ;
ALTER TABLE wallet.topups ADD COLUMN IF NOT EXISTS expected_on DATE;
-- What the wallet was given before the bank paid. Part of amount.
ALTER TABLE wallet.topups ADD COLUMN IF NOT EXISTS advanced INT8 NOT NULL DEFAULT 0;
ALTER TABLE wallet.topups ADD COLUMN IF NOT EXISTS advance_journal_id UUID REFERENCES ledger.journals (id);
-- Set when the money came back: why, and what the wallet could not cover.
ALTER TABLE wallet.topups ADD COLUMN IF NOT EXISTS return_code STRING;
ALTER TABLE wallet.topups ADD COLUMN IF NOT EXISTS returned_at TIMESTAMPTZ;
ALTER TABLE wallet.topups ADD COLUMN IF NOT EXISTS return_journal_id UUID REFERENCES ledger.journals (id);
ALTER TABLE wallet.topups ADD COLUMN IF NOT EXISTS shortfall INT8 NOT NULL DEFAULT 0;
