-- Prepaid deals: a shop sells "pay $50, get $55" to its regulars. The money a
-- customer then holds at the shop is prepaid money (prepaid schema); this is
-- what the shop offers and who bought which offer.
USE jwallet;

CREATE SCHEMA IF NOT EXISTS deals;
GRANT ALL ON SCHEMA deals TO ruby_core;
GRANT USAGE ON SCHEMA deals TO ops_reader;
ALTER DEFAULT PRIVILEGES IN SCHEMA deals GRANT ALL ON TABLES TO ruby_core;
ALTER DEFAULT PRIVILEGES IN SCHEMA deals GRANT SELECT ON TABLES TO ops_reader;

-- Terms never change once written: a shop stops a deal and makes another, so
-- whoever bought it keeps what they were shown.
CREATE TABLE IF NOT EXISTS deals.offers (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id UUID NOT NULL REFERENCES onboarding.merchants (id),
  currency    STRING(3) NOT NULL,
  -- What the customer pays, and what they can then buy with it.
  price       INT8 NOT NULL CHECK (price BETWEEN 500 AND 50000),
  value       INT8 NOT NULL,
  -- "10 flat whites for the price of 9" is the same deal put in things instead
  -- of money, at the price of one on the day it was made.
  item        STRING CHECK (length(item) BETWEEN 1 AND 60),
  pieces      INT4 CHECK (pieces BETWEEN 2 AND 50),
  paid_pieces INT4 CHECK (paid_pieces >= 1),
  status      STRING NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE', 'STOPPED')),
  created_by  STRING NOT NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  -- Always better than paying as you go, and never so good that it must be a slip.
  CONSTRAINT worth_buying CHECK (value > price AND value * 2 <= price * 3),
  CONSTRAINT item_is_whole CHECK (num_nulls(item, pieces, paid_pieces) IN (0, 3)),
  CONSTRAINT pieces_add_up CHECK (price * pieces = value * paid_pieces),
  INDEX offers_by_merchant (merchant_id, status, price)
);

-- One order that sells a deal. The order says whether it was paid.
CREATE TABLE IF NOT EXISTS deals.sales (
  order_id    UUID PRIMARY KEY REFERENCES orders.orders (id),
  offer_id    UUID NOT NULL REFERENCES deals.offers (id),
  merchant_id UUID NOT NULL,
  buyer_id    UUID NOT NULL,
  credit_id   UUID NOT NULL UNIQUE,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX sales_by_offer (offer_id) STORING (credit_id)
);
