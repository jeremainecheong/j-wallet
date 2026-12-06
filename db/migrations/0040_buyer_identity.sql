-- Buyer KYC. As for merchants (0009), the facts are kept apart (MaplePay
-- guide, chapter 01): what the buyer told us (profile), the outcome of each
-- evidence check (verification_checks), J-Wallet's own decision about the
-- buyer (tiers), and restrictions that ops place. Wallet limits follow from
-- the tier; core enforces them when money would enter or leave a wallet.
--
-- Identity documents, selfies and dates of birth are collected and checked by
-- Stripe Identity and never stored here: a check keeps only its outcome.
-- Numbered high on purpose so it does not collide with other open PRs.
USE jwallet;

-- What the buyer says about themselves. version goes up whenever a fact that
-- a check verified changes, so an older check no longer counts.
CREATE TABLE IF NOT EXISTS identity.buyer_profiles (
  buyer_id   UUID PRIMARY KEY,
  first_name STRING NOT NULL,
  last_name  STRING NOT NULL,
  country    STRING(2) NOT NULL,
  version    INT8 NOT NULL DEFAULT 1,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- One evidence check: a Stripe Identity verification session, or a sandbox
-- stand-in. The row exists before Stripe is called, so the create uses a
-- durable idempotency key; provider_ref is set once.
CREATE TABLE IF NOT EXISTS identity.verification_checks (
  id              UUID PRIMARY KEY,
  buyer_id        UUID NOT NULL REFERENCES identity.buyer_profiles (buyer_id),
  profile_version INT8 NOT NULL,
  provider        STRING NOT NULL CHECK (provider IN ('stripe_identity', 'sandbox')),
  provider_ref    STRING UNIQUE,
  create_key      STRING NOT NULL,
  status          STRING NOT NULL DEFAULT 'PENDING' CHECK (status IN (
                    'PENDING', 'PROCESSING', 'REQUIRES_INPUT', 'VERIFIED', 'CANCELED')),
  last_error_code STRING,
  observed_at     TIMESTAMPTZ,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX checks_by_buyer (buyer_id, created_at DESC)
);

-- J-Wallet's decision, recomputed whenever the evidence or a restriction
-- changes. Money paths read this one row, never the evidence. A buyer with no
-- row is UNVERIFIED.
CREATE TABLE IF NOT EXISTS identity.buyer_tiers (
  buyer_id   UUID PRIMARY KEY,
  tier       STRING NOT NULL CHECK (tier IN ('UNVERIFIED', 'BASIC', 'VERIFIED')),
  check_id   UUID REFERENCES identity.verification_checks (id),
  decided_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Ops stop one product for a buyer. A restriction stops an operation; it
-- moves no money.
CREATE TABLE IF NOT EXISTS identity.buyer_restrictions (
  id         UUID PRIMARY KEY,
  buyer_id   UUID NOT NULL,
  product    STRING NOT NULL CHECK (product IN ('top_up', 'send_money')),
  reason     STRING NOT NULL,
  created_by STRING NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  lifted_by  STRING,
  lifted_at  TIMESTAMPTZ,
  INDEX buyer_restrictions_active (buyer_id) WHERE lifted_at IS NULL
);

-- The ops console may read decisions and outcomes, never write them.
GRANT USAGE ON SCHEMA identity TO ops_reader;
GRANT SELECT ON identity.buyer_tiers, identity.verification_checks, identity.buyer_restrictions TO ops_reader;
