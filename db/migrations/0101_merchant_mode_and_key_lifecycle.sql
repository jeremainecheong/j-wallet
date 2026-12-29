-- Merchants belong to an organisation and are either test or live. Merchants
-- made before team accounts, or by an operator, have no organisation: they
-- work through their API keys only.
USE jwallet;

ALTER TABLE onboarding.merchants ADD COLUMN IF NOT EXISTS organisation_id UUID REFERENCES accounts.organisations (id);
ALTER TABLE onboarding.merchants ADD COLUMN IF NOT EXISTS mode STRING NOT NULL DEFAULT 'TEST';
ALTER TABLE onboarding.merchants ADD CONSTRAINT IF NOT EXISTS merchants_mode CHECK (mode IN ('TEST', 'LIVE'));
CREATE UNIQUE INDEX IF NOT EXISTS merchants_one_per_mode
  ON onboarding.merchants (organisation_id, mode) WHERE organisation_id IS NOT NULL;

-- Keys can be named, expire (the grace period after a roll) and show when
-- they were last used.
ALTER TABLE onboarding.api_keys ADD COLUMN IF NOT EXISTS name STRING NOT NULL DEFAULT '';
ALTER TABLE onboarding.api_keys ADD COLUMN IF NOT EXISTS created_by UUID REFERENCES accounts.users (id);
ALTER TABLE onboarding.api_keys ADD COLUMN IF NOT EXISTS last_used_at TIMESTAMPTZ;
ALTER TABLE onboarding.api_keys ADD COLUMN IF NOT EXISTS expires_at TIMESTAMPTZ;
