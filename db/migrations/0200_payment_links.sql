-- Payment links: something a merchant sells at an address (and its QR code)
-- instead of through code. Each buyer who taps Pay gets an ordinary order that
-- remembers the link it came from.
USE jwallet;

CREATE TABLE IF NOT EXISTS orders.payment_links (
  id               UUID PRIMARY KEY,
  -- The public part of the address, /pay/<code>. Short, so the QR code stays coarse enough to scan from paper.
  code             STRING NOT NULL UNIQUE,
  merchant_id      UUID NOT NULL REFERENCES onboarding.merchants (id),
  title            STRING NOT NULL,
  description      STRING NOT NULL DEFAULT '',
  -- FIXED: everyone pays amount. OPEN: the buyer chooses, from min_amount up.
  pricing          STRING NOT NULL CHECK (pricing IN ('FIXED', 'OPEN')),
  amount           INT8 CHECK (amount > 0),
  min_amount       INT8 CHECK (min_amount > 0),
  suggested_amount INT8 CHECK (suggested_amount > 0),
  currency         STRING(3) NOT NULL,
  -- How many can be sold; NULL for no limit.
  quantity         INT8 CHECK (quantity > 0),
  -- Units sold or being paid for right now. Kept only while quantity is set.
  taken            INT8 NOT NULL DEFAULT 0,
  status           STRING NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE', 'CLOSED')),
  return_url       STRING NOT NULL DEFAULT '',
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT price_fits_pricing CHECK (
    (pricing = 'FIXED' AND amount IS NOT NULL AND min_amount IS NULL AND suggested_amount IS NULL)
    OR (pricing = 'OPEN' AND amount IS NULL AND min_amount IS NOT NULL)
  ),
  -- Backstop for the claim in core: a limited link never sells more than it has.
  CONSTRAINT never_oversold CHECK (taken >= 0 AND (quantity IS NULL OR taken <= quantity)),
  INDEX payment_links_by_merchant (merchant_id, created_at DESC)
);

ALTER TABLE orders.orders ADD COLUMN IF NOT EXISTS payment_link_id UUID REFERENCES orders.payment_links (id);

-- A link's sales: their count and sum, and the newest first.
CREATE INDEX IF NOT EXISTS orders_by_payment_link ON orders.orders (payment_link_id, created_at DESC)
  STORING (status, amount) WHERE payment_link_id IS NOT NULL;
