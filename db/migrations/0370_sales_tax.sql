-- Sales tax, and what each order was for.
--
-- A shop has its own rates. When an order is made, each of its lines keeps
-- the rate it was sold under and the tax inside its price, so changing a rate
-- never rewrites a past sale.
USE jwallet;

CREATE SCHEMA IF NOT EXISTS tax;
GRANT ALL ON SCHEMA tax TO ruby_core;
GRANT USAGE ON SCHEMA tax TO ops_reader, python_recon;
ALTER DEFAULT PRIVILEGES IN SCHEMA tax GRANT ALL ON TABLES TO ruby_core;
ALTER DEFAULT PRIVILEGES IN SCHEMA tax GRANT SELECT ON TABLES TO ops_reader;

CREATE TABLE IF NOT EXISTS tax.rates (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id UUID NOT NULL REFERENCES onboarding.merchants (id),
  name        STRING NOT NULL,
  -- Parts per million: 8.875% is 88750. Zero is a real rate (zero-rated goods).
  percent_ppm INT4 NOT NULL CHECK (percent_ppm BETWEEN 0 AND 500000),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  archived_at TIMESTAMPTZ,
  INDEX rates_in_use (merchant_id, created_at) WHERE archived_at IS NULL
);

-- Read with the merchant row on every order, so shops without tax pay nothing
-- for it. No foreign key back: rates already point here.
ALTER TABLE onboarding.merchants ADD COLUMN IF NOT EXISTS tax_rate_id UUID;
-- Whether the shop's prices already have the tax in them.
ALTER TABLE onboarding.merchants ADD COLUMN IF NOT EXISTS tax_inclusive BOOL NOT NULL DEFAULT false;
-- The registration number printed on receipts.
ALTER TABLE onboarding.merchants ADD COLUMN IF NOT EXISTS tax_number STRING NOT NULL DEFAULT '';
-- When the shop's day starts, for its reports. An IANA name.
ALTER TABLE onboarding.merchants ADD COLUMN IF NOT EXISTS time_zone STRING NOT NULL DEFAULT 'UTC';

-- The rate an item is sold under. NULL is the shop's default.
ALTER TABLE orders.till_items ADD COLUMN IF NOT EXISTS tax_rate_id UUID;
ALTER TABLE orders.till_items ADD COLUMN IF NOT EXISTS untaxed BOOL NOT NULL DEFAULT false;

-- What an order was for. The lines of an order add up to its amount.
CREATE TABLE IF NOT EXISTS orders.order_lines (
  order_id    UUID NOT NULL REFERENCES orders.orders (id),
  position    INT4 NOT NULL,
  merchant_id UUID NOT NULL,
  -- AMOUNT is the one line of an order made with an amount and nothing else.
  kind        STRING NOT NULL CHECK (kind IN ('SALE', 'TIP', 'SHIPPING', 'GIFT_CARD', 'AMOUNT')),
  name        STRING NOT NULL,
  -- What was chosen, such as "Large, oat milk".
  detail      STRING,
  -- The shop's item (orders.till_items), when it was one. Names change; this does not.
  product_id  UUID,
  quantity    INT4 NOT NULL CHECK (quantity > 0),
  -- What the customer pays for the whole line, after discounts, tax included.
  amount      INT8 NOT NULL CHECK (amount >= 0),
  -- The part of amount that is tax. tax_name is NULL when none applies.
  tax         INT8 NOT NULL DEFAULT 0 CHECK (tax BETWEEN 0 AND amount),
  tax_rate_id UUID,
  tax_name    STRING,
  tax_ppm     INT4,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (order_id, position),
  CHECK (tax_name IS NOT NULL OR tax = 0)
);

-- Sales rung up before there were lines.
INSERT INTO orders.order_lines (order_id, position, merchant_id, kind, name, quantity, amount, created_at)
SELECT s.order_id, l.n - 1, s.merchant_id, 'SALE', l.line->>'name', (l.line->>'quantity')::INT4,
       (l.line->>'price')::INT8 * (l.line->>'quantity')::INT8, s.created_at
  FROM orders.till_sales AS s, ROWS FROM (jsonb_array_elements(s.lines)) WITH ORDINALITY AS l (line, n)
 WHERE s.order_id IS NOT NULL
    ON CONFLICT DO NOTHING;
INSERT INTO orders.order_lines (order_id, position, merchant_id, kind, name, quantity, amount, created_at)
SELECT s.order_id, jsonb_array_length(s.lines), s.merchant_id, 'TIP', 'Tip', 1, o.amount - s.subtotal, s.created_at
  FROM orders.till_sales AS s JOIN orders.orders AS o ON o.id = s.order_id
 WHERE o.amount > s.subtotal
    ON CONFLICT DO NOTHING;
