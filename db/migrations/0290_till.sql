-- The till: a shop takes payment at the counter. Staff put a sale together,
-- the customer scans its code and pays an ordinary order from their phone.
USE jwallet;

-- What staff can tap. Archived items stay, so an old till screen that still
-- shows one gets a clear refusal.
CREATE TABLE IF NOT EXISTS orders.till_items (
  id          UUID PRIMARY KEY,
  merchant_id UUID NOT NULL REFERENCES onboarding.merchants (id),
  name        STRING NOT NULL,
  price       INT8 NOT NULL CHECK (price > 0),
  currency    STRING(3) NOT NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  archived_at TIMESTAMPTZ,
  INDEX till_items_on_sale (merchant_id, created_at) WHERE archived_at IS NULL
);

CREATE TABLE IF NOT EXISTS orders.till_settings (
  merchant_id UUID PRIMARY KEY REFERENCES onboarding.merchants (id),
  -- Whether customers are offered to add a tip.
  tips        BOOL NOT NULL DEFAULT false
);

-- One sale. The customer's order is made when they press Pay, because until
-- then a tip can change its amount. A sale has at most one order that can be
-- paid; whether the sale is paid is the order's status, kept nowhere else.
CREATE TABLE IF NOT EXISTS orders.till_sales (
  id           UUID PRIMARY KEY,
  -- The public part of the address behind the QR code, /t/<code>.
  code         STRING NOT NULL UNIQUE,
  merchant_id  UUID NOT NULL REFERENCES onboarding.merchants (id),
  -- The team member (accounts.users) who rang it up. NULL when made with an API key.
  taken_by     UUID,
  -- [{"name", "price", "quantity"}], as they were when rung up.
  lines        JSONB NOT NULL,
  subtotal     INT8 NOT NULL CHECK (subtotal > 0),
  currency     STRING(3) NOT NULL,
  tips         BOOL NOT NULL,
  -- Shown to the customer only once they have paid, and known to the till
  -- from the start, so staff can check a payment while the shop is offline.
  confirmation STRING(4) NOT NULL,
  order_id     UUID UNIQUE REFERENCES orders.orders (id),
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  -- The customer's phone opened the page.
  opened_at    TIMESTAMPTZ,
  cancelled_at TIMESTAMPTZ,
  expires_at   TIMESTAMPTZ NOT NULL,
  INDEX till_sales_by_merchant (merchant_id, created_at DESC)
);

-- After this moment no payment for the order can start. NULL for no limit.
ALTER TABLE orders.orders ADD COLUMN IF NOT EXISTS pay_before TIMESTAMPTZ;

-- An order's refunds, for a day's totals and every order page.
CREATE INDEX IF NOT EXISTS refunds_by_order ON payments.refunds (order_id, created_at);
