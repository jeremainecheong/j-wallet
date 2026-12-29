-- How J-Wallet charges its merchants: plans, the rates a payment is charged,
-- subscriptions, usage and invoices.
--
-- Three things are kept apart. A plan says what a merchant pays. The rates on
-- onboarding.merchants are what a payment is actually charged, read together
-- with the merchant row so pricing adds no query to a payment. Stripe Billing
-- collects the subscription; core decides what the merchant is entitled to.
USE jwallet;

CREATE SCHEMA IF NOT EXISTS billing;
GRANT ALL ON SCHEMA billing TO ruby_core;
GRANT USAGE ON SCHEMA billing TO ops_reader;
ALTER DEFAULT PRIVILEGES IN SCHEMA billing GRANT ALL ON TABLES TO ruby_core;
ALTER DEFAULT PRIVILEGES IN SCHEMA billing GRANT SELECT ON TABLES TO ops_reader;

-- fee_bps (0006) is the card rate. fee_fixed is added once per order. Wallet
-- payments use their own rate when one is set, else the card rate.
ALTER TABLE onboarding.merchants ADD COLUMN IF NOT EXISTS fee_fixed INT8 NOT NULL DEFAULT 0 CHECK (fee_fixed >= 0);
ALTER TABLE onboarding.merchants ADD COLUMN IF NOT EXISTS wallet_fee_bps INT4 CHECK (wallet_fee_bps BETWEEN 0 AND 10000);
ALTER TABLE onboarding.merchants ADD COLUMN IF NOT EXISTS wallet_fee_fixed INT8 CHECK (wallet_fee_fixed >= 0);

-- The catalogue, written by core from packs/billing/config/plans.yml. A
-- published version never changes: a new price is a new version, and
-- subscribers stay on the version they bought until they change plan.
CREATE TABLE IF NOT EXISTS billing.plans (
  id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code              STRING NOT NULL,
  version           INT4 NOT NULL CHECK (version > 0),
  name              STRING NOT NULL,
  description       STRING NOT NULL,
  position          INT4 NOT NULL,
  currency          STRING(3) NOT NULL,
  monthly_price     INT8 NOT NULL CHECK (monthly_price >= 0),
  card_fee_bps      INT4 NOT NULL CHECK (card_fee_bps BETWEEN 0 AND 10000),
  card_fee_fixed    INT8 NOT NULL CHECK (card_fee_fixed >= 0),
  wallet_fee_bps    INT4 NOT NULL CHECK (wallet_fee_bps BETWEEN 0 AND 10000),
  wallet_fee_fixed  INT8 NOT NULL CHECK (wallet_fee_fixed >= 0),
  -- Payments a month before overage. NULL: unlimited, never overage.
  included_payments INT8 CHECK (included_payments >= 0),
  overage_price     INT8 NOT NULL DEFAULT 0 CHECK (overage_price >= 0),
  -- {"webhook_endpoints": 3, ...}; a missing name means unlimited.
  limits            JSONB NOT NULL DEFAULT '{}',
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (code, version)
);

-- Who is billed. One account may cover several merchants (an organisation's
-- live and test merchants); organisation_id is set when there is one.
CREATE TABLE IF NOT EXISTS billing.accounts (
  id                     UUID PRIMARY KEY,
  organisation_id        UUID UNIQUE,
  plan_id                UUID NOT NULL REFERENCES billing.plans (id),
  -- A downgrade or cancellation that takes effect when the period ends.
  pending_plan_id        UUID REFERENCES billing.plans (id),
  -- Rates agreed with this customer; plan changes leave them alone.
  custom_rates           BOOL NOT NULL DEFAULT false,
  stripe_customer_id     STRING UNIQUE,
  stripe_subscription_id STRING UNIQUE,
  checkout_session_id    STRING,
  -- NULL without a subscription (the free plan).
  subscription_status    STRING CHECK (subscription_status IN ('ACTIVE', 'TRIALING', 'PAST_DUE')),
  current_period_start   TIMESTAMPTZ,
  current_period_end     TIMESTAMPTZ,
  card_brand             STRING,
  card_last4             STRING,
  card_exp_month         INT4,
  card_exp_year          INT4,
  -- When Stripe was read for the state above; older reads are ignored.
  observed_at            TIMESTAMPTZ,
  created_at             TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at             TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK ((subscription_status IS NULL) = (stripe_subscription_id IS NULL)),
  INDEX accounts_period_end (current_period_end) WHERE stripe_subscription_id IS NOT NULL
);

CREATE TABLE IF NOT EXISTS billing.account_merchants (
  merchant_id UUID PRIMARY KEY REFERENCES onboarding.merchants (id),
  account_id  UUID NOT NULL REFERENCES billing.accounts (id),
  -- Whether this merchant's payments count as usage.
  billable    BOOL NOT NULL DEFAULT true,
  INDEX account_merchants_by_account (account_id)
);

-- One subscription period and the plan in force when it ended. CLOSED waits
-- for its overage to be put on an invoice; BILLED is final.
CREATE TABLE IF NOT EXISTS billing.periods (
  id                     UUID PRIMARY KEY,
  account_id             UUID NOT NULL REFERENCES billing.accounts (id),
  plan_id                UUID NOT NULL REFERENCES billing.plans (id),
  starts_at              TIMESTAMPTZ NOT NULL,
  ends_at                TIMESTAMPTZ NOT NULL,
  status                 STRING NOT NULL DEFAULT 'OPEN' CHECK (status IN ('OPEN', 'CLOSED', 'BILLED')),
  -- Counted once, when the period closes.
  payments               INT8,
  overage_payments       INT8,
  overage_amount         INT8,
  stripe_invoice_item_id STRING UNIQUE,
  created_at             TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (ends_at > starts_at),
  UNIQUE (account_id, starts_at),
  INDEX periods_unbilled (account_id) WHERE status = 'CLOSED'
);

-- Usage of finished days, so a month is not counted again on every read.
-- Always derivable from payments; rolled_through says which days are done.
CREATE TABLE IF NOT EXISTS billing.usage_daily (
  merchant_id UUID NOT NULL REFERENCES onboarding.merchants (id),
  day         DATE NOT NULL,
  payments    INT8 NOT NULL,
  volume      INT8 NOT NULL,
  fees        INT8 NOT NULL,
  PRIMARY KEY (merchant_id, day)
);

CREATE TABLE IF NOT EXISTS billing.usage_rollups (
  merchant_id    UUID PRIMARY KEY REFERENCES onboarding.merchants (id),
  -- Every day before this one is in usage_daily (days without payments have no row).
  rolled_through DATE NOT NULL,
  INDEX usage_rollups_due (rolled_through)
);

-- Every change of a merchant's rates, never updated.
CREATE TABLE IF NOT EXISTS billing.rate_changes (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id      UUID NOT NULL REFERENCES onboarding.merchants (id),
  source           STRING NOT NULL CHECK (source IN ('PLAN', 'CUSTOM')),
  plan_id          UUID REFERENCES billing.plans (id),
  card_fee_bps     INT4 NOT NULL,
  card_fee_fixed   INT8 NOT NULL,
  wallet_fee_bps   INT4 NOT NULL,
  wallet_fee_fixed INT8 NOT NULL,
  reason           STRING NOT NULL,
  created_by       STRING NOT NULL,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX rate_changes_by_merchant (merchant_id, created_at)
);

-- Subscription invoices as Stripe last reported them. journal_id is set once
-- the money is in the ledger.
CREATE TABLE IF NOT EXISTS billing.invoices (
  id                       UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  account_id               UUID NOT NULL REFERENCES billing.accounts (id),
  stripe_invoice_id        STRING NOT NULL UNIQUE,
  number                   STRING,
  status                   STRING NOT NULL CHECK (status IN ('DRAFT', 'OPEN', 'PAID', 'UNCOLLECTIBLE', 'VOID')),
  amount_due               INT8 NOT NULL,
  amount_paid              INT8 NOT NULL,
  currency                 STRING(3) NOT NULL,
  description              STRING NOT NULL DEFAULT '',
  hosted_url               STRING,
  pdf_url                  STRING,
  next_attempt_at          TIMESTAMPTZ,
  stripe_payment_intent_id STRING,
  -- What Stripe took from the card, which can be less than amount_paid.
  amount_charged           INT8 NOT NULL DEFAULT 0,
  journal_id               UUID UNIQUE REFERENCES ledger.journals (id),
  observed_at              TIMESTAMPTZ NOT NULL,
  issued_at                TIMESTAMPTZ NOT NULL,
  paid_at                  TIMESTAMPTZ,
  INDEX invoices_by_account (account_id, issued_at),
  INDEX invoices_paid (paid_at) WHERE journal_id IS NOT NULL
);

-- Recon reads paid invoices: each is a charge in Stripe (ADR 0003).
GRANT USAGE ON SCHEMA billing TO python_recon;
GRANT SELECT ON billing.invoices TO python_recon;
