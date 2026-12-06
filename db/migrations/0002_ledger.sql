-- Double-entry ledger. Amounts are INT8 minor units. Postings are append-only;
-- the postings of one journal sum to zero per currency (checked by core at
-- commit time and by the ledger integrity job).
USE jwallet;

CREATE TABLE IF NOT EXISTS ledger.ledger_accounts (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_type  STRING NOT NULL CHECK (owner_type IN ('wallet', 'merchant', 'platform')),
  owner_id    UUID,
  purpose     STRING NOT NULL,
  currency    STRING(3) NOT NULL,
  -- Accounts that may never go negative (wallets, merchant available).
  non_negative BOOL NOT NULL DEFAULT true,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (owner_type, owner_id, purpose, currency)
);

CREATE TABLE IF NOT EXISTS ledger.journals (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  kind                STRING NOT NULL,
  reference_type      STRING NOT NULL,
  reference_id        UUID NOT NULL,
  reverses_journal_id UUID REFERENCES ledger.journals (id),
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX journals_by_reference (reference_type, reference_id)
);

CREATE TABLE IF NOT EXISTS ledger.postings (
  id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  journal_id        UUID NOT NULL REFERENCES ledger.journals (id),
  ledger_account_id UUID NOT NULL REFERENCES ledger.ledger_accounts (id),
  amount            INT8 NOT NULL CHECK (amount <> 0),
  currency          STRING(3) NOT NULL,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX postings_by_journal (journal_id),
  INDEX postings_by_account (ledger_account_id, created_at)
);

-- Materialised balance per ledger account, updated in the same transaction as
-- its postings, with the row locked FOR UPDATE in ledger-account-id order.
CREATE TABLE IF NOT EXISTS ledger.balances (
  ledger_account_id UUID PRIMARY KEY REFERENCES ledger.ledger_accounts (id),
  amount            INT8 NOT NULL DEFAULT 0,
  version           INT8 NOT NULL DEFAULT 0,
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Journals and postings are never changed after commit; corrections are new
-- linked journals.
REVOKE UPDATE ON ledger.journals, ledger.postings FROM ruby_core;
