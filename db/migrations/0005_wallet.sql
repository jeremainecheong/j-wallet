-- Buyer wallets and P2P transfers. A wallet's money is the balance of its own
-- ledger account; these tables only say who owns what and why money moved.
USE jwallet;

CREATE TABLE IF NOT EXISTS wallet.wallets (
  id                UUID PRIMARY KEY,
  owner_id          UUID NOT NULL,
  currency          STRING(3) NOT NULL,
  ledger_account_id UUID NOT NULL UNIQUE REFERENCES ledger.ledger_accounts (id),
  status            STRING NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE', 'FROZEN', 'CLOSED')),
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (owner_id, currency)
);

CREATE TABLE IF NOT EXISTS wallet.transfers (
  id             UUID PRIMARY KEY,
  from_wallet_id UUID NOT NULL REFERENCES wallet.wallets (id),
  to_wallet_id   UUID NOT NULL REFERENCES wallet.wallets (id),
  amount         INT8 NOT NULL CHECK (amount > 0),
  currency       STRING(3) NOT NULL,
  journal_id     UUID NOT NULL UNIQUE REFERENCES ledger.journals (id),
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (from_wallet_id <> to_wallet_id),
  INDEX transfers_by_from (from_wallet_id, created_at),
  INDEX transfers_by_to (to_wallet_id, created_at)
);
