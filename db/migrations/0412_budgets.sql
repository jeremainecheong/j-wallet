-- What a buyer means to spend in a month, on everything or at one shop. A
-- budget never stops a payment; it only tells its owner how it is going.
USE jwallet;

CREATE TABLE IF NOT EXISTS wallet.budgets (
  id          UUID PRIMARY KEY,
  wallet_id   UUID NOT NULL REFERENCES wallet.wallets (id),
  -- Null: everything the wallet's owner spends.
  merchant_id UUID REFERENCES onboarding.merchants (id),
  amount      INT8 NOT NULL CHECK (amount > 0),
  -- Where the owner lives, so a month starts when theirs does.
  time_zone   STRING NOT NULL,
  -- The month (YYYY-MM) and share of the budget the owner was last told about.
  told_month  STRING(7),
  told_level  INT4 NOT NULL DEFAULT 0,
  checked_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE INDEX budgets_one_overall (wallet_id) WHERE merchant_id IS NULL,
  UNIQUE INDEX budgets_one_per_shop (wallet_id, merchant_id) WHERE merchant_id IS NOT NULL,
  INDEX budgets_by_check (checked_at)
);

GRANT SELECT ON wallet.budgets TO mailer;
-- What someone means to spend is their own business.
REVOKE SELECT ON wallet.budgets FROM ops_reader;
