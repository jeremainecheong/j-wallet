-- Merchant onboarding through Stripe Connect. The business, the person acting
-- for it and the products it asks for are separate facts (MaplePay guide,
-- chapter 01). Stripe's verification state is evidence; whether a merchant may
-- take payments or receive payouts is J-Wallet's own decision, computed from
-- that evidence and from restrictions that ops place.
--
-- Identity documents, dates of birth and tax ids are collected by Stripe's
-- hosted onboarding and never stored here.
USE jwallet;

-- The legal entity that holds the merchant relationship.
CREATE TABLE IF NOT EXISTS onboarding.legal_entities (
  merchant_id   UUID PRIMARY KEY REFERENCES onboarding.merchants (id),
  business_type STRING NOT NULL CHECK (business_type IN ('individual', 'company', 'non_profit', 'government_entity')),
  legal_name    STRING NOT NULL,
  country       STRING(2) NOT NULL,
  support_email STRING NOT NULL,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- People connected to the business. Authenticating as a representative does
-- not verify the business, and being named as an owner grants no access.
CREATE TABLE IF NOT EXISTS onboarding.people (
  id           UUID PRIMARY KEY,
  merchant_id  UUID NOT NULL REFERENCES onboarding.merchants (id),
  relationship STRING NOT NULL CHECK (relationship IN ('representative', 'owner', 'director', 'executive')),
  first_name   STRING NOT NULL,
  last_name    STRING NOT NULL,
  email        STRING NOT NULL,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX people_by_merchant (merchant_id)
);

-- Exactly one representative per merchant.
CREATE UNIQUE INDEX IF NOT EXISTS people_one_representative
  ON onboarding.people (merchant_id) WHERE relationship = 'representative';

-- Products the merchant asked for. Requesting is not qualifying.
CREATE TABLE IF NOT EXISTS onboarding.capability_requests (
  merchant_id  UUID NOT NULL REFERENCES onboarding.merchants (id),
  capability   STRING NOT NULL CHECK (capability IN ('card_payments', 'transfers')),
  requested_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (merchant_id, capability)
);

-- The merchant's Stripe connected account and the last state read from it.
-- The row exists (with no account id) before Stripe is called, so the create
-- uses a durable idempotency key; stripe_account_id is set once.
CREATE TABLE IF NOT EXISTS onboarding.connected_accounts (
  merchant_id         UUID PRIMARY KEY REFERENCES onboarding.merchants (id),
  stripe_account_id   STRING UNIQUE,
  create_key          STRING NOT NULL,
  charges_enabled     BOOL NOT NULL DEFAULT false,
  payouts_enabled     BOOL NOT NULL DEFAULT false,
  details_submitted   BOOL NOT NULL DEFAULT false,
  capabilities        JSONB NOT NULL DEFAULT '{}',
  requirements        JSONB NOT NULL DEFAULT '{}',
  verification_status STRING NOT NULL DEFAULT 'ACCOUNT_PENDING' CHECK (verification_status IN (
                        'ACCOUNT_PENDING', 'ACTION_REQUIRED', 'VERIFICATION_PENDING', 'VERIFIED', 'RESTRICTED', 'REJECTED')),
  observed_at         TIMESTAMPTZ,
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Restrictions ops place on one product. A restriction stops an operation; it
-- is not a debit, refund or payout, which each need their own record.
CREATE TABLE IF NOT EXISTS onboarding.restrictions (
  id          UUID PRIMARY KEY,
  merchant_id UUID NOT NULL REFERENCES onboarding.merchants (id),
  product     STRING NOT NULL CHECK (product IN ('accept_payments', 'receive_payouts')),
  reason      STRING NOT NULL,
  created_by  STRING NOT NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  lifted_by   STRING,
  lifted_at   TIMESTAMPTZ,
  INDEX restrictions_active (merchant_id) WHERE lifted_at IS NULL
);
