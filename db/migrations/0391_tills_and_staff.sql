-- Tills: the devices a shop sells on, each at one place. Staff: the people who
-- stand at them. They need no email address; they tap their name and type a PIN.
-- A shop with neither works as before.
USE jwallet;

CREATE TABLE IF NOT EXISTS orders.till_registers (
  id          UUID PRIMARY KEY,
  merchant_id UUID NOT NULL REFERENCES onboarding.merchants (id),
  -- NULL for a shop that has no locations.
  location_id UUID REFERENCES onboarding.locations (id),
  name        STRING NOT NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  archived_at TIMESTAMPTZ,
  INDEX till_registers_by_merchant (merchant_id, created_at)
);

-- Every place opened so far gets the till it has been using.
INSERT INTO orders.till_registers (id, merchant_id, location_id, name)
SELECT gen_random_uuid(), l.merchant_id, l.id, 'Till 1' FROM onboarding.locations AS l
WHERE l.archived_at IS NULL AND NOT EXISTS (SELECT 1 FROM orders.till_registers AS r WHERE r.location_id = l.id);

CREATE TABLE IF NOT EXISTS onboarding.staff (
  id          UUID PRIMARY KEY,
  merchant_id UUID NOT NULL REFERENCES onboarding.merchants (id),
  name        STRING NOT NULL,
  pin_salt    BYTES NOT NULL,
  pin_hash    BYTES NOT NULL,
  -- Wrong PINs in a row, and when the next try is allowed.
  pin_misses  INT8 NOT NULL DEFAULT 0,
  pin_wait    TIMESTAMPTZ,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  archived_at TIMESTAMPTZ,
  INDEX staff_by_merchant (merchant_id, created_at)
);

-- Where someone works. Nobody listed here works everywhere.
CREATE TABLE IF NOT EXISTS onboarding.staff_locations (
  staff_id    UUID NOT NULL REFERENCES onboarding.staff (id),
  location_id UUID NOT NULL REFERENCES onboarding.locations (id),
  PRIMARY KEY (staff_id, location_id)
);

-- Someone is at a till. Only the hash of what the till holds is kept.
CREATE TABLE IF NOT EXISTS onboarding.staff_sign_ins (
  token_hash BYTES PRIMARY KEY,
  staff_id   UUID NOT NULL REFERENCES onboarding.staff (id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at TIMESTAMPTZ NOT NULL,
  INDEX staff_sign_ins_by_staff (staff_id)
);

ALTER TABLE orders.till_sales ADD COLUMN IF NOT EXISTS register_id UUID REFERENCES orders.till_registers (id);
-- Who stood at the till. taken_by stays the account the device is signed in with.
ALTER TABLE orders.till_sales ADD COLUMN IF NOT EXISTS staff_id UUID REFERENCES onboarding.staff (id);
