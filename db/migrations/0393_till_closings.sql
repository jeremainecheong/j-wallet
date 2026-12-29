-- The end of the day at a till. Its totals are fixed then, and every paid
-- sale and every refund is in exactly one closing.
USE jwallet;

CREATE TABLE IF NOT EXISTS orders.till_closings (
  id           UUID PRIMARY KEY,
  merchant_id  UUID NOT NULL REFERENCES onboarding.merchants (id),
  -- Both NULL for a shop that sells without tills.
  register_id  UUID REFERENCES orders.till_registers (id),
  location_id  UUID REFERENCES onboarding.locations (id),
  -- What the count runs over: the till, or the merchant when it has none.
  till_id      UUID NOT NULL,
  number       INT8 NOT NULL CHECK (number > 0),
  -- From the closing before it, or the first sale in this one.
  opened_at    TIMESTAMPTZ NOT NULL,
  closed_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  -- Whoever stood at the till, and the account it was signed in with.
  staff_id     UUID REFERENCES onboarding.staff (id),
  closed_by    UUID,
  sales        INT8 NOT NULL,
  -- As in the day's totals: taken is what customers paid, tips included.
  taken        INT8 NOT NULL,
  discounts    INT8 NOT NULL,
  tips         INT8 NOT NULL,
  rewards      INT8 NOT NULL,
  fees         INT8 NOT NULL,
  from_balance INT8 NOT NULL,
  from_card    INT8 NOT NULL,
  refunds      INT8 NOT NULL,
  refunded     INT8 NOT NULL,
  UNIQUE (till_id, number),
  INDEX till_closings_by_merchant (merchant_id, closed_at DESC)
);

ALTER TABLE orders.till_sales ADD COLUMN IF NOT EXISTS closing_id UUID REFERENCES orders.till_closings (id);
CREATE INDEX IF NOT EXISTS till_sales_by_closing ON orders.till_sales (closing_id) WHERE closing_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS till_sales_not_closed ON orders.till_sales (merchant_id, register_id, created_at) WHERE closing_id IS NULL;

CREATE TABLE IF NOT EXISTS orders.till_closing_refunds (
  refund_id  UUID PRIMARY KEY REFERENCES payments.refunds (id),
  closing_id UUID NOT NULL REFERENCES orders.till_closings (id),
  INDEX till_closing_refunds_by_closing (closing_id)
);
