-- When people worked, and whether tips are shared between them.
USE jwallet;

CREATE TABLE IF NOT EXISTS onboarding.staff_settings (
  merchant_id UUID PRIMARY KEY REFERENCES onboarding.merchants (id),
  -- Whether staff clock in and out at the till.
  clock       BOOL NOT NULL DEFAULT false,
  -- Whether a tip is shared by everyone clocked in, or kept by who sold.
  share_tips  BOOL NOT NULL DEFAULT false
);

CREATE TABLE IF NOT EXISTS onboarding.staff_shifts (
  id          UUID PRIMARY KEY,
  merchant_id UUID NOT NULL REFERENCES onboarding.merchants (id),
  staff_id    UUID NOT NULL REFERENCES onboarding.staff (id),
  -- NULL for a shop without locations.
  location_id UUID REFERENCES onboarding.locations (id),
  started_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  -- NULL while they are working.
  ended_at    TIMESTAMPTZ,
  -- The team member (accounts.users) who last set the times by hand.
  changed_by  UUID,
  CHECK (ended_at > started_at),
  INDEX staff_shifts_by_merchant (merchant_id, started_at DESC)
);

-- Nobody works twice at once.
CREATE UNIQUE INDEX IF NOT EXISTS staff_shifts_one_open ON onboarding.staff_shifts (staff_id) WHERE ended_at IS NULL;

-- The shop's rule when the sale was made, so changing it leaves past tips alone.
ALTER TABLE orders.till_sales ADD COLUMN IF NOT EXISTS share_tips BOOL NOT NULL DEFAULT false;
