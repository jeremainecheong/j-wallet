-- The online store: customers order ahead from a shop's own page and pick it
-- up. What it sells is orders.till_items where online is true.
USE jwallet;

-- The same table as in 0390, which was merged before this file but runs after it on a new database.
CREATE TABLE IF NOT EXISTS onboarding.locations (
  id          UUID PRIMARY KEY,
  merchant_id UUID NOT NULL REFERENCES onboarding.merchants (id),
  name        STRING NOT NULL,
  address     STRING NOT NULL DEFAULT '',
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  archived_at TIMESTAMPTZ,
  INDEX locations_by_merchant (merchant_id, created_at)
);

CREATE TABLE IF NOT EXISTS orders.stores (
  merchant_id  UUID PRIMARY KEY REFERENCES onboarding.merchants (id),
  -- The public part of its address, /s/<slug>.
  slug         STRING NOT NULL UNIQUE,
  -- Whether anyone can see it.
  published    BOOL NOT NULL DEFAULT false,
  about        STRING NOT NULL DEFAULT '',
  address      STRING NOT NULL DEFAULT '',
  -- "Ring the bell at the side door."
  pickup_note  STRING NOT NULL DEFAULT '',
  photo_id     UUID,
  -- Where orders are made and picked up, when the shop has locations.
  location_id  UUID REFERENCES onboarding.locations (id),
  -- On the shop's clock (merchants.time_zone).
  -- {"mon": [[480, 1020]], ...}: opening and closing in minutes after midnight.
  hours        JSONB NOT NULL DEFAULT '{}',
  -- ["2027-01-01", ...]
  closed_dates JSONB NOT NULL DEFAULT '[]',
  -- How long an order takes to make.
  prep_minutes INT8 NOT NULL DEFAULT 10 CHECK (prep_minutes BETWEEN 0 AND 240),
  slot_minutes INT8 NOT NULL DEFAULT 15 CHECK (slot_minutes IN (5, 10, 15, 30, 60)),
  -- The most orders to have ready within one slot. NULL for any number.
  slot_limit   INT8 CHECK (slot_limit > 0),
  -- 0: today only.
  days_ahead   INT8 NOT NULL DEFAULT 1 CHECK (days_ahead BETWEEN 0 AND 14),
  -- No new orders until then.
  paused_until TIMESTAMPTZ,
  updated_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- One order from a store. Whether it is paid is its order's status, kept
-- nowhere else; stage says how far the shop is and means nothing before that.
CREATE TABLE IF NOT EXISTS orders.store_orders (
  id           UUID PRIMARY KEY,
  order_id     UUID NOT NULL UNIQUE REFERENCES orders.orders (id),
  merchant_id  UUID NOT NULL REFERENCES onboarding.merchants (id),
  -- The public part of the page the customer follows it on, /o/<code>.
  code         STRING NOT NULL UNIQUE,
  -- What staff call out, like K47. Short, so it comes back after a while.
  number       STRING(3) NOT NULL,
  customer     STRING NOT NULL,
  buyer_id     UUID,
  -- Where to say it is ready, for someone without an account.
  email        STRING,
  note         STRING NOT NULL DEFAULT '',
  -- Catalog::Lines, as the till's.
  lines        JSONB NOT NULL,
  -- As soon as possible: pickup_at is then our estimate when it was ordered.
  asap         BOOL NOT NULL,
  pickup_at    TIMESTAMPTZ NOT NULL,
  prep_minutes INT8 NOT NULL,
  stage        STRING NOT NULL DEFAULT 'NEW' CHECK (stage IN ('NEW', 'PREPARING', 'READY', 'COLLECTED', 'CANCELLED')),
  cancelled_by STRING CHECK (cancelled_by IN ('SHOP', 'CUSTOMER')),
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  started_at   TIMESTAMPTZ,
  ready_at     TIMESTAMPTZ,
  -- Collected or cancelled.
  closed_at    TIMESTAMPTZ,
  INDEX store_orders_by_pickup (merchant_id, pickup_at),
  INDEX store_orders_closed (merchant_id, closed_at DESC) WHERE closed_at IS NOT NULL
);

-- The mailer says when an order is ready or cancelled.
GRANT SELECT ON orders.stores, orders.store_orders, onboarding.locations TO mailer;
