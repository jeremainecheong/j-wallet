-- Card top-ups into a wallet, and funding plans: the split of an order's
-- amount between the buyer's wallet and a card that the buyer approved.
-- Execution follows the approved plan; it never switches instruments.
USE jwallet;

-- One row per top-up: what the buyer asked for and, once the card attempt is
-- captured, the journal that credited the wallet.
CREATE TABLE IF NOT EXISTS wallet.topups (
  id                 UUID PRIMARY KEY,
  wallet_id          UUID NOT NULL REFERENCES wallet.wallets (id),
  payment_attempt_id UUID NOT NULL UNIQUE REFERENCES payments.payment_attempts (id),
  amount             INT8 NOT NULL CHECK (amount > 0),
  currency           STRING(3) NOT NULL,
  status             STRING NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING', 'SUCCEEDED', 'FAILED')),
  journal_id         UUID UNIQUE REFERENCES ledger.journals (id),
  created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  completed_at       TIMESTAMPTZ,
  INDEX topups_by_wallet (wallet_id, created_at)
);

-- The buyer's approval and the plan it selected, in one row. A plan has a
-- wallet leg, a card leg, or both; the legs sum to the order amount.
CREATE TABLE IF NOT EXISTS orders.funding_plans (
  id                       UUID PRIMARY KEY,
  order_id                 UUID NOT NULL REFERENCES orders.orders (id),
  buyer_id                 UUID NOT NULL,
  currency                 STRING(3) NOT NULL,
  wallet_id                UUID REFERENCES wallet.wallets (id),
  wallet_amount            INT8 NOT NULL DEFAULT 0 CHECK (wallet_amount >= 0),
  stripe_payment_method_id STRING,
  card_amount              INT8 NOT NULL DEFAULT 0 CHECK (card_amount >= 0),
  -- APPROVED: chosen, not yet executed. SUPERSEDED: replaced by a newer
  -- approval before execution. EXECUTING: wallet leg held, card attempt
  -- running. SUCCEEDED and FAILED are final.
  status                   STRING NOT NULL DEFAULT 'APPROVED'
                           CHECK (status IN ('APPROVED', 'SUPERSEDED', 'EXECUTING', 'SUCCEEDED', 'FAILED')),
  payment_attempt_id       UUID UNIQUE,
  hold_journal_id          UUID REFERENCES ledger.journals (id),
  failure_code             STRING,
  approved_at              TIMESTAMPTZ NOT NULL DEFAULT now(),
  completed_at             TIMESTAMPTZ,
  CHECK (wallet_amount + card_amount > 0),
  CHECK ((wallet_amount = 0) = (wallet_id IS NULL)),
  CHECK ((card_amount = 0) = (stripe_payment_method_id IS NULL)),
  INDEX funding_plans_by_order (order_id, approved_at)
);

-- At most one plan per order that is approved, running or done.
CREATE UNIQUE INDEX IF NOT EXISTS funding_plans_one_live_per_order
  ON orders.funding_plans (order_id) WHERE status IN ('APPROVED', 'EXECUTING', 'SUCCEEDED');

ALTER TABLE payments.payment_attempts
  ADD CONSTRAINT IF NOT EXISTS payment_attempts_funding_plan_fk
  FOREIGN KEY (funding_plan_id) REFERENCES orders.funding_plans (id);

-- A split order is paid by two payments, one per leg, so "paid once" becomes
-- one successful payment per order and method.
ALTER TABLE payments.payments ADD COLUMN IF NOT EXISTS funding_plan_id UUID REFERENCES orders.funding_plans (id);
-- safe: no query names this index
DROP INDEX IF EXISTS payments.payments@payments_one_success_per_order;
CREATE UNIQUE INDEX IF NOT EXISTS payments_one_success_per_order_method
  ON payments.payments (order_id, method) WHERE status = 'SUCCEEDED';
