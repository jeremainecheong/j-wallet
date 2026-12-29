-- Money customers pay a shop ahead of time and spend there later: gift cards
-- and prepaid deals. It is owed to whoever holds it until it is spent, so it
-- sits in a ledger account of its own per shop (purpose 'prepaid'), which
-- always holds what the shop's credits here add up to.
USE jwallet;

CREATE SCHEMA IF NOT EXISTS prepaid;
GRANT ALL ON SCHEMA prepaid TO ruby_core;
GRANT USAGE ON SCHEMA prepaid TO ops_reader, python_recon;
ALTER DEFAULT PRIVILEGES IN SCHEMA prepaid GRANT ALL ON TABLES TO ruby_core;

CREATE TABLE IF NOT EXISTS prepaid.credits (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id  UUID NOT NULL REFERENCES onboarding.merchants (id),
  kind         STRING NOT NULL CHECK (kind IN ('GIFT_CARD', 'DEAL')),
  currency     STRING(3) NOT NULL,
  -- What it was sold for, and what it can buy: $50 and $55 for a deal.
  paid         INT8 NOT NULL CHECK (paid > 0),
  value        INT8 NOT NULL CHECK (value > 0),
  -- Free to spend, and set aside for orders being paid right now.
  balance      INT8 NOT NULL DEFAULT 0 CHECK (balance >= 0),
  held         INT8 NOT NULL DEFAULT 0 CHECK (held >= 0),
  -- The buyer it belongs to; NULL while nobody has claimed it.
  owner_id     UUID,
  -- WAITING    sold, not paid yet: it holds nothing
  -- ACTIVE     can be spent, also when nothing is left
  -- FROZEN     the payment that bought it is disputed or being checked
  -- CANCELLED  a dispute was lost: the money went back to the buyer
  status       STRING NOT NULL DEFAULT 'WAITING' CHECK (status IN ('WAITING', 'ACTIVE', 'FROZEN', 'CANCELLED')),
  -- The order that sold it.
  order_id     UUID NOT NULL UNIQUE REFERENCES orders.orders (id),
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  activated_at TIMESTAMPTZ,
  CONSTRAINT never_overfull CHECK (balance + held <= value),
  CONSTRAINT waiting_is_empty CHECK (status != 'WAITING' OR balance + held = 0),
  INDEX credits_by_owner (owner_id, merchant_id, created_at),
  INDEX credits_by_merchant (merchant_id, created_at DESC) STORING (kind, currency, paid, value, balance, held, status)
);

-- What each order takes from which credit. PLANNED holds nothing; HELD is set
-- aside while the rest of the order is being paid; SPENT is the shop's.
CREATE TABLE IF NOT EXISTS prepaid.uses (
  order_id   UUID NOT NULL REFERENCES orders.orders (id),
  credit_id  UUID NOT NULL REFERENCES prepaid.credits (id),
  position   INT4 NOT NULL,
  amount     INT8 NOT NULL CHECK (amount > 0),
  -- What refunds have put back on the credit.
  returned   INT8 NOT NULL DEFAULT 0,
  status     STRING NOT NULL DEFAULT 'PLANNED' CHECK (status IN ('PLANNED', 'HELD', 'SPENT')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (order_id, credit_id),
  CONSTRAINT returned_was_spent CHECK (returned BETWEEN 0 AND amount AND (returned = 0 OR status = 'SPENT')),
  INDEX uses_by_credit (credit_id, created_at DESC)
);

-- The part of amount that prepaid money covers. The rest is what a card or
-- balance pays.
ALTER TABLE orders.orders ADD COLUMN IF NOT EXISTS prepaid_amount INT8 NOT NULL DEFAULT 0
  CHECK (prepaid_amount BETWEEN 0 AND amount);
-- Set on an order that sells a credit: GIFT_CARD or DEAL.
ALTER TABLE orders.orders ADD COLUMN IF NOT EXISTS prepaid_kind STRING CHECK (prepaid_kind IN ('GIFT_CARD', 'DEAL'));

-- The prepaid part of an order is a payment of its own, without a fee: the
-- shop paid that when it sold the credit.
ALTER TABLE payments.payments DROP CONSTRAINT IF EXISTS check_method;
ALTER TABLE payments.payments ADD CONSTRAINT check_method CHECK (method IN ('WALLET', 'CARD', 'PREPAID'));
ALTER TABLE payments.payments DROP CONSTRAINT IF EXISTS payment_method_source;
ALTER TABLE payments.payments ADD CONSTRAINT payment_method_source CHECK (
  (method = 'WALLET' AND wallet_id IS NOT NULL) OR (method = 'CARD' AND payment_attempt_id IS NOT NULL)
  OR (method = 'PREPAID' AND fee = 0)
);

-- Who paid, when prepaid money covered all of it: no wallet or card says so.
ALTER TABLE payments.payments ADD COLUMN IF NOT EXISTS buyer_id UUID;
ALTER TABLE payments.payments ADD COLUMN IF NOT EXISTS receipt_email STRING;

-- What a refund of a sold credit took off that credit.
ALTER TABLE payments.refunds ADD COLUMN IF NOT EXISTS prepaid_cut INT8 NOT NULL DEFAULT 0 CHECK (prepaid_cut >= 0);

GRANT SELECT ON prepaid.credits, prepaid.uses TO ops_reader;
GRANT SELECT ON prepaid.credits TO python_recon;
