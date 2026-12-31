-- A shop with very many customers opens their page without everybody being
-- counted again each time. See Customers::Figures.
USE jwallet;

CREATE TABLE IF NOT EXISTS customers.figures (
  merchant_id UUID PRIMARY KEY REFERENCES onboarding.merchants (id),
  -- Numbers only, nothing about any one customer. NULL while they are made for the first time.
  figures     JSONB,
  made_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  -- When somebody last began to make new ones.
  turn_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- The page's first rows: who was in last.
CREATE INDEX IF NOT EXISTS customers_by_last_visit ON customers.customers (merchant_id, last_visit_at DESC, id DESC);
-- Finding one by the code on their card.
CREATE INDEX IF NOT EXISTS customers_by_code ON customers.customers (merchant_id, code);
