-- Locations: the places a shop sells from. A shop without any works as
-- before; an order that was not taken at a place has no location.
USE jwallet;

CREATE TABLE IF NOT EXISTS onboarding.locations (
  id          UUID PRIMARY KEY,
  merchant_id UUID NOT NULL REFERENCES onboarding.merchants (id),
  name        STRING NOT NULL,
  -- As it should read on a receipt, on one line. May be empty.
  address     STRING NOT NULL DEFAULT '',
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  -- A closed location stays, because its past sales point at it.
  archived_at TIMESTAMPTZ,
  INDEX locations_by_merchant (merchant_id, created_at)
);

-- Two open places with one name could not be told apart.
CREATE UNIQUE INDEX IF NOT EXISTS locations_one_name
  ON onboarding.locations (merchant_id, lower(name)) WHERE archived_at IS NULL;

ALTER TABLE orders.orders ADD COLUMN IF NOT EXISTS location_id UUID REFERENCES onboarding.locations (id);
