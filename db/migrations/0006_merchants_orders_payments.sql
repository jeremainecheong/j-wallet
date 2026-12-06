-- Merchants, orders and payments funded from a buyer's wallet balance.
-- Merchant money lives in ledger accounts owned by the funds module; these
-- tables say who the merchant is, what was ordered and how it was paid.
USE jwallet;

CREATE TABLE IF NOT EXISTS onboarding.merchants (
  id         UUID PRIMARY KEY,
  name       STRING NOT NULL,
  -- Platform fee in basis points (290 = 2.90%), taken from each payment.
  fee_bps    INT4 NOT NULL DEFAULT 0 CHECK (fee_bps BETWEEN 0 AND 10000),
  status     STRING NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE', 'SUSPENDED')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS orders.orders (
  id                 UUID PRIMARY KEY,
  merchant_id        UUID NOT NULL REFERENCES onboarding.merchants (id),
  intent             STRING NOT NULL CHECK (intent IN ('CAPTURE', 'AUTHORIZE')),
  amount             INT8 NOT NULL CHECK (amount > 0),
  currency           STRING(3) NOT NULL,
  status             STRING NOT NULL DEFAULT 'CREATED' CHECK (status IN ('CREATED', 'APPROVED', 'COMPLETED', 'VOIDED')),
  merchant_reference STRING NOT NULL DEFAULT '',
  created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  completed_at       TIMESTAMPTZ,
  INDEX orders_by_merchant (merchant_id, created_at)
);

CREATE TABLE IF NOT EXISTS payments.payments (
  id         UUID PRIMARY KEY,
  order_id   UUID NOT NULL REFERENCES orders.orders (id),
  method     STRING NOT NULL CHECK (method IN ('WALLET')),
  wallet_id  UUID NOT NULL REFERENCES wallet.wallets (id),
  amount     INT8 NOT NULL CHECK (amount > 0),
  fee        INT8 NOT NULL CHECK (fee >= 0 AND fee <= amount),
  currency   STRING(3) NOT NULL,
  status     STRING NOT NULL CHECK (status IN ('SUCCEEDED')),
  journal_id UUID NOT NULL UNIQUE REFERENCES ledger.journals (id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX payments_by_wallet (wallet_id, created_at)
);

-- Backstop for the order-row lock in core: an order is paid at most once.
CREATE UNIQUE INDEX IF NOT EXISTS payments_one_success_per_order
  ON payments.payments (order_id) WHERE status = 'SUCCEEDED';
