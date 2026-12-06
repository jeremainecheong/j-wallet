-- Secret API keys that merchants use to call the REST API in edge_api.
-- Only a SHA-256 of each secret is stored: the secret is shown once, when the
-- key is created. Secrets are 256 random bits, so a plain hash suffices (no
-- password stretching needed).
USE jwallet;

CREATE TABLE IF NOT EXISTS onboarding.api_keys (
  id          UUID PRIMARY KEY,
  merchant_id UUID NOT NULL REFERENCES onboarding.merchants (id),
  -- The first characters of the secret, safe to show in a dashboard.
  prefix      STRING NOT NULL,
  secret_hash BYTES NOT NULL UNIQUE,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  revoked_at  TIMESTAMPTZ,
  INDEX api_keys_by_merchant (merchant_id)
);
