-- Gift cards: a customer buys money to spend at one shop and gives it to
-- somebody. The money is prepaid money (prepaid.credits); this is what is said
-- on the card, the code that opens it, and whether a shop sells them.
USE jwallet;

CREATE SCHEMA IF NOT EXISTS gifts;
GRANT ALL ON SCHEMA gifts TO ruby_core;
GRANT USAGE ON SCHEMA gifts TO ops_reader, mailer;
ALTER DEFAULT PRIVILEGES IN SCHEMA gifts GRANT ALL ON TABLES TO ruby_core;

CREATE TABLE IF NOT EXISTS gifts.shops (
  merchant_id UUID PRIMARY KEY REFERENCES onboarding.merchants (id),
  -- In the address of the page that sells them: /gift/<code>.
  code        STRING NOT NULL UNIQUE,
  currency    STRING(3) NOT NULL DEFAULT 'USD',
  enabled     BOOL NOT NULL DEFAULT true,
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS gifts.cards (
  credit_id   UUID PRIMARY KEY REFERENCES prepaid.credits (id),
  merchant_id UUID NOT NULL,
  order_id    UUID NOT NULL UNIQUE,
  from_name   STRING NOT NULL DEFAULT '' CHECK (length(from_name) <= 60),
  to_name     STRING NOT NULL DEFAULT '' CHECK (length(to_name) <= 60),
  message     STRING NOT NULL DEFAULT '' CHECK (length(message) <= 200),
  -- Where to send it. NULL when the buyer passes it on themselves.
  to_email    STRING,
  -- Who bought it; NULL without an account.
  buyer_id    UUID,
  -- When somebody saved it to their wallet. prepaid.credits says who.
  claimed_at  TIMESTAMPTZ,
  -- The end of the code, for the shop's list and for a customer who asks.
  last4       STRING(4) NOT NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX cards_by_buyer (buyer_id) WHERE buyer_id IS NOT NULL,
  INDEX cards_by_email (to_email) WHERE to_email IS NOT NULL
);

-- Whoever has a code has the money, so it stays out of what staff can read.
CREATE TABLE IF NOT EXISTS gifts.codes (
  code      STRING PRIMARY KEY,
  credit_id UUID NOT NULL UNIQUE REFERENCES gifts.cards (credit_id)
);

GRANT SELECT ON gifts.shops, gifts.cards TO ops_reader;
GRANT SELECT ON gifts.cards, gifts.codes TO mailer;
