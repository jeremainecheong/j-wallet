-- Switches for features (docs/architecture/0027). What exists, and what each
-- does when nobody has touched it, is in the code (packs/features); here is
-- only what staff changed.
USE jwallet;

CREATE SCHEMA IF NOT EXISTS features;
GRANT ALL ON SCHEMA features TO ruby_core;
ALTER DEFAULT PRIVILEGES IN SCHEMA features GRANT ALL ON TABLES TO ruby_core;

CREATE TABLE IF NOT EXISTS features.switches (
  key        STRING PRIMARY KEY,
  -- Off for everybody, whatever else is set.
  stopped    BOOL NOT NULL DEFAULT false,
  -- Of shops that nobody decided about one by one.
  percentage INT8 NOT NULL CHECK (percentage BETWEEN 0 AND 100),
  version    INT8 NOT NULL DEFAULT 1,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Shops decided about one by one.
CREATE TABLE IF NOT EXISTS features.shops (
  key         STRING NOT NULL,
  merchant_id UUID NOT NULL REFERENCES onboarding.merchants (id),
  enabled     BOOL NOT NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (key, merchant_id),
  INDEX shops_by_merchant (merchant_id)
);

-- One row that is different after every change. Each core reads it twice a
-- second, and the rest only when it differs.
CREATE TABLE IF NOT EXISTS features.stamp (
  id    INT8 PRIMARY KEY CHECK (id = 1),
  value UUID NOT NULL
);

-- Who changed what. Only added to.
CREATE TABLE IF NOT EXISTS features.changes (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  key         STRING NOT NULL,
  action      STRING NOT NULL,
  merchant_id UUID,
  percentage  INT8,
  -- NULL when the switch turned itself off.
  operator_id UUID,
  note        STRING NOT NULL DEFAULT '',
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX changes_by_key (key, created_at DESC)
);
