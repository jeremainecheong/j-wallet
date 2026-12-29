-- Discount codes: a shop makes a code, a customer types it at checkout and
-- pays less. A discount is a lower price, not money, so nothing about it is in
-- the ledger: orders.amount becomes what the customer pays, and payments,
-- fees, refunds and limits all follow from that.
USE jwallet;

CREATE TABLE IF NOT EXISTS orders.discounts (
  id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id       UUID NOT NULL REFERENCES onboarding.merchants (id),
  -- Upper case; what customers type is upper-cased too.
  code              STRING NOT NULL,
  kind              STRING NOT NULL CHECK (kind IN ('PERCENT', 'AMOUNT')),
  currency          STRING(3) NOT NULL,
  percent_bps       INT4 CHECK (percent_bps BETWEEN 100 AND 9000),
  amount            INT8 CHECK (amount > 0),
  -- The least an order must come to, before the discount and without its tip.
  min_spend         INT8 NOT NULL DEFAULT 0 CHECK (min_spend >= 0),
  -- How many orders may use it; NULL for no limit.
  max_uses          INT8 CHECK (max_uses > 0),
  -- Orders paid or being paid with it right now. Kept only while max_uses is
  -- set, so a code without a limit has no row that every checkout queues on.
  uses              INT8 NOT NULL DEFAULT 0,
  once_per_customer BOOL NOT NULL DEFAULT false,
  expires_at        TIMESTAMPTZ,
  status            STRING NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE', 'STOPPED')),
  created_by        STRING NOT NULL,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT value_fits_kind CHECK ((kind = 'PERCENT') = (percent_bps IS NOT NULL) AND (kind = 'AMOUNT') = (amount IS NOT NULL)),
  CONSTRAINT never_overused CHECK (uses >= 0 AND (max_uses IS NULL OR uses <= max_uses)),
  INDEX discounts_by_merchant (merchant_id, created_at DESC)
);
CREATE UNIQUE INDEX IF NOT EXISTS discounts_one_active_code ON orders.discounts (merchant_id, code) WHERE status = 'ACTIVE';

-- amount is what the customer pays: discount_amount has already been taken off.
ALTER TABLE orders.orders ADD COLUMN IF NOT EXISTS discount_id UUID REFERENCES orders.discounts (id);
ALTER TABLE orders.orders ADD COLUMN IF NOT EXISTS discount_code STRING;
ALTER TABLE orders.orders ADD COLUMN IF NOT EXISTS discount_amount INT8 NOT NULL DEFAULT 0 CHECK (discount_amount >= 0);
-- The part of amount that is a tip. Staff get all of it: codes never reduce it.
ALTER TABLE orders.orders ADD COLUMN IF NOT EXISTS tip_amount INT8 NOT NULL DEFAULT 0 CHECK (tip_amount >= 0);
-- What its lines (orders.order_lines) came to before the code: [[amount, tax], ...], in order.
ALTER TABLE orders.orders ADD COLUMN IF NOT EXISTS full_lines JSONB;

-- A code's results: how often it was used and what that sold.
CREATE INDEX IF NOT EXISTS orders_by_discount ON orders.orders (discount_id)
  STORING (status, amount, discount_amount) WHERE discount_id IS NOT NULL;

-- One order using a code: written when its payment starts, deleted when that
-- payment falls through.
CREATE TABLE IF NOT EXISTS orders.discount_uses (
  order_id    UUID PRIMARY KEY REFERENCES orders.orders (id),
  discount_id UUID NOT NULL REFERENCES orders.discounts (id),
  -- NULL for someone without an account.
  buyer_id    UUID,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX discount_uses_by_buyer (discount_id, buyer_id)
);
