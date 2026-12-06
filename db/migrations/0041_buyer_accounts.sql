-- Buyer accounts: a buyer signs in with their email address and a one-time
-- code (no password), like a consumer wallet. buyer_id is the id the wallet,
-- order and KYC tables already use; buyers who only ever used the sandbox
-- demo sign-in have no row here.
USE jwallet;

CREATE TABLE IF NOT EXISTS identity.buyer_accounts (
  buyer_id           UUID PRIMARY KEY,
  -- Lowercased and trimmed. One account per address.
  email              STRING NOT NULL UNIQUE,
  -- The buyer's Stripe Customer, created the first time they save a card.
  stripe_customer_id STRING UNIQUE,
  created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  last_sign_in_at    TIMESTAMPTZ
);

-- One-time sign-in codes. Only a hash of the code is stored. A code is good
-- for ten minutes and five guesses, and is used at most once.
CREATE TABLE IF NOT EXISTS identity.sign_in_codes (
  id          UUID PRIMARY KEY,
  email       STRING NOT NULL,
  code_hash   BYTES NOT NULL,
  expires_at  TIMESTAMPTZ NOT NULL,
  attempts    INT8 NOT NULL DEFAULT 0,
  consumed_at TIMESTAMPTZ,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX sign_in_codes_by_email (email, created_at DESC)
);

-- Cards a buyer saved to their Stripe Customer. Card details come from
-- Stripe's PaymentMethod, never from the browser. Removed cards keep their
-- row (removed_at) so old payments still show which card paid.
CREATE TABLE IF NOT EXISTS identity.saved_payment_methods (
  id                       UUID PRIMARY KEY,
  buyer_id                 UUID NOT NULL REFERENCES identity.buyer_accounts (buyer_id),
  stripe_payment_method_id STRING NOT NULL UNIQUE,
  brand                    STRING NOT NULL,
  last4                    STRING(4) NOT NULL,
  exp_month                INT8 NOT NULL,
  exp_year                 INT8 NOT NULL,
  is_default               BOOL NOT NULL DEFAULT false,
  created_at               TIMESTAMPTZ NOT NULL DEFAULT now(),
  removed_at               TIMESTAMPTZ,
  INDEX saved_payment_methods_by_buyer (buyer_id, created_at DESC)
);

-- At most one default card per buyer.
CREATE UNIQUE INDEX IF NOT EXISTS saved_payment_methods_one_default
  ON identity.saved_payment_methods (buyer_id) WHERE is_default AND removed_at IS NULL;
