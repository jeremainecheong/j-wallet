-- Reports: what each shop's day came to, worked out from the ledger.
--
-- Everything here can be rebuilt from the ledger at any time (Reports::Rollup).
-- Taking money never waits for it, so nothing here has a foreign key to a row
-- a payment needs. A row's day is the shop's own calendar day.
USE jwallet;

CREATE SCHEMA IF NOT EXISTS reports;
GRANT ALL ON SCHEMA reports TO ruby_core;
GRANT USAGE ON SCHEMA reports TO ops_reader;
ALTER DEFAULT PRIVILEGES IN SCHEMA reports GRANT ALL ON TABLES TO ruby_core;
ALTER DEFAULT PRIVILEGES IN SCHEMA reports GRANT SELECT ON TABLES TO ops_reader;

-- How far a shop's days are worked out. Rows of later days are ignored, and
-- written over when their turn comes.
CREATE TABLE IF NOT EXISTS reports.shops (
  merchant_id   UUID PRIMARY KEY,
  -- The clock and the rules the rows were made with. When either changes, they are made again.
  time_zone     STRING NOT NULL,
  version       INT4 NOT NULL,
  -- The last day worked out. NULL before the first.
  built_through DATE,
  updated_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Money in and out of the shop by hour. net is what the ledger moved, and
-- net = gross + fee + reward + prepaid, so costs are negative.
CREATE TABLE IF NOT EXISTS reports.hours (
  merchant_id UUID NOT NULL,
  day         DATE NOT NULL,
  hour        INT4 NOT NULL,
  currency    STRING(3) NOT NULL,
  -- payment, refund, refund_failed, dispute, dispute_fee, payout or other.
  type        STRING NOT NULL,
  -- How it was paid (payments.payments.method); '' for what is not about one payment.
  method      STRING NOT NULL,
  -- TILL, LINK, SUBSCRIPTION or ONLINE; ''.
  channel     STRING NOT NULL,
  -- Zeros when the sale was at no location.
  location_id UUID NOT NULL,
  count       INT8 NOT NULL,
  -- Orders paid. One paid in two ways counts once, on its first payment.
  orders      INT8 NOT NULL,
  gross       INT8 NOT NULL,
  fee         INT8 NOT NULL,
  -- The part customers paid with rewards.
  reward      INT8 NOT NULL,
  -- The part they paid with a gift card, sold earlier.
  prepaid     INT8 NOT NULL,
  net         INT8 NOT NULL,
  PRIMARY KEY (merchant_id, day, hour, currency, type, method, channel, location_id)
);

-- What was sold and refunded, with the tax inside it. A day's amounts add up
-- to the gross of its payments and refunds.
CREATE TABLE IF NOT EXISTS reports.items (
  merchant_id UUID NOT NULL,
  day         DATE NOT NULL,
  id          UUID NOT NULL DEFAULT gen_random_uuid(),
  currency    STRING(3) NOT NULL,
  -- A refund is of an amount, not of an item, so its rows have no name.
  refunded    BOOL NOT NULL,
  -- orders.order_lines.kind.
  kind        STRING NOT NULL,
  product_id  UUID,
  name        STRING NOT NULL,
  detail      STRING NOT NULL,
  tax_name    STRING,
  tax_ppm     INT4,
  channel     STRING NOT NULL,
  location_id UUID NOT NULL,
  quantity    INT8 NOT NULL,
  amount      INT8 NOT NULL,
  tax         INT8 NOT NULL,
  PRIMARY KEY (merchant_id, day, id)
);

-- How much each part of the shop's balance changed in a day. All days added
-- up are the balance, which is how the reports are checked against the ledger.
CREATE TABLE IF NOT EXISTS reports.accounts (
  merchant_id UUID NOT NULL,
  day         DATE NOT NULL,
  currency    STRING(3) NOT NULL,
  -- ledger.ledger_accounts.purpose.
  purpose     STRING NOT NULL,
  change      INT8 NOT NULL,
  PRIMARY KEY (merchant_id, day, currency, purpose)
);
