-- What a plan lets people have: "1 coffee a day", "8 classes a month".
-- Like the price it never changes, so nobody ends up with less than they joined for.
USE jwallet;

ALTER TABLE subscriptions.plans ADD COLUMN IF NOT EXISTS includes STRING;
ALTER TABLE subscriptions.plans ADD COLUMN IF NOT EXISTS includes_count INT4 CHECK (includes_count BETWEEN 1 AND 100);
ALTER TABLE subscriptions.plans ADD COLUMN IF NOT EXISTS includes_every STRING CHECK (includes_every IN ('DAY', 'PERIOD'));

-- One coffee handed over.
CREATE TABLE IF NOT EXISTS subscriptions.uses (
  id              UUID PRIMARY KEY,
  subscription_id UUID NOT NULL REFERENCES subscriptions.subscriptions (id),
  merchant_id     UUID NOT NULL,
  -- When the day (the shop's own) or period it is counted in began.
  counts_from     TIMESTAMPTZ NOT NULL,
  used_at         TIMESTAMPTZ NOT NULL,
  -- The customer on their phone, or the shop for them.
  used_by         STRING NOT NULL CHECK (used_by IN ('BUYER', 'SHOP')),
  -- The shop took it back: a wrong tap, or nothing was handed over.
  undone_at       TIMESTAMPTZ,
  INDEX uses_by_subscription (subscription_id, used_at DESC) STORING (merchant_id, counts_from, used_by, undone_at),
  INDEX uses_by_merchant (merchant_id, used_at DESC) STORING (subscription_id, counts_from, used_by, undone_at)
);
