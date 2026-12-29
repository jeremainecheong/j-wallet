-- One product list for everything a shop sells through: its till and its
-- online store. orders.till_items keeps its name, because the previous
-- release reads it, and becomes that list.
USE jwallet;

ALTER TABLE orders.till_items ADD COLUMN IF NOT EXISTS description STRING NOT NULL DEFAULT '';
-- The heading it stands under. Empty for none.
ALTER TABLE orders.till_items ADD COLUMN IF NOT EXISTS category STRING NOT NULL DEFAULT '';
-- What the customer chooses: [{"id", "name", "kind", "choices": [{"id", "name", "price", "available"}]}].
-- price is added to the product's own. kind is ONE (exactly one choice) or ANY (none, some or all).
ALTER TABLE orders.till_items ADD COLUMN IF NOT EXISTS options JSONB NOT NULL DEFAULT '[]';
-- How many are left. NULL when the shop does not count this one.
ALTER TABLE orders.till_items ADD COLUMN IF NOT EXISTS stock INT8;
ALTER TABLE orders.till_items ADD CONSTRAINT IF NOT EXISTS never_oversold CHECK (stock >= 0);
-- Whether the online store sells it. The till always does.
ALTER TABLE orders.till_items ADD COLUMN IF NOT EXISTS online BOOL NOT NULL DEFAULT false;
ALTER TABLE orders.till_items ADD COLUMN IF NOT EXISTS photo_id UUID;

-- Small pictures (Catalog::Photos::MAX_BYTES), never changed, so they can be cached for good.
CREATE TABLE IF NOT EXISTS orders.product_photos (
  id          UUID PRIMARY KEY,
  merchant_id UUID NOT NULL REFERENCES onboarding.merchants (id),
  type        STRING NOT NULL CHECK (type IN ('image/webp', 'image/jpeg', 'image/png')),
  bytes       BYTES NOT NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX product_photos_by_merchant (merchant_id, created_at)
);

-- What an order takes out of stock. taken says whether it is out right now:
-- true from the moment a payment starts, false again if that payment fails.
CREATE TABLE IF NOT EXISTS orders.order_stock (
  order_id   UUID NOT NULL REFERENCES orders.orders (id),
  product_id UUID NOT NULL REFERENCES orders.till_items (id),
  quantity   INT8 NOT NULL CHECK (quantity > 0),
  taken      BOOL NOT NULL DEFAULT false,
  PRIMARY KEY (order_id, product_id)
);

-- Whether order_stock has rows for it, so paying any other order reads nothing more.
ALTER TABLE orders.orders ADD COLUMN IF NOT EXISTS holds_stock BOOL NOT NULL DEFAULT false;
