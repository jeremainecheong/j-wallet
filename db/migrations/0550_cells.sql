-- Cells (docs/architecture/0031): several copies of jwallet, each with a database of its own and
-- its share of shops and wallets. Every cell has these tables.
USE jwallet;

-- Wallets that live in another cell and have paid or been refunded here. Their balance is there;
-- here it is zero but for the length of a payment.
CREATE TABLE IF NOT EXISTS placement.visitors (
  wallet_id UUID PRIMARY KEY,
  cluster   STRING NOT NULL,               -- where the wallet lives
  since     TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Where a refund goes home to, and for which order. Before cells that was always "home".
ALTER TABLE placement.homecomings ADD COLUMN IF NOT EXISTS cluster STRING NOT NULL DEFAULT 'home';
ALTER TABLE placement.homecomings ADD COLUMN IF NOT EXISTS order_id UUID;
ALTER TABLE placement.homecomings ADD COLUMN IF NOT EXISTS merchant_name STRING;

-- What the buyer's history says about a payment to a shop in another cell.
ALTER TABLE placement.crossings ADD COLUMN IF NOT EXISTS merchant_name STRING;
ALTER TABLE placement.crossings ADD COLUMN IF NOT EXISTS order_reference STRING;

-- How busy this cell's database is, from 0 to 1, written by its own mover. Other cells read it
-- here before they send a shop. One row.
CREATE TABLE IF NOT EXISTS placement.load (
  cluster STRING PRIMARY KEY,
  busy    FLOAT8 NOT NULL,
  at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Room promised to shops that are on their way here, so that two busy cells do not both fill it.
CREATE TABLE IF NOT EXISTS placement.arrivals (
  merchant_id UUID PRIMARY KEY,
  busy        FLOAT8 NOT NULL,
  expires_at  TIMESTAMPTZ NOT NULL
);

-- Shops the balancer moved, and why. It never touches one that a person moved.
ALTER TABLE placement.shops ADD COLUMN IF NOT EXISTS automatic BOOL NOT NULL DEFAULT false;
ALTER TABLE placement.shops ADD COLUMN IF NOT EXISTS reason STRING;
ALTER TABLE placement.shops ADD COLUMN IF NOT EXISTS decided_at TIMESTAMPTZ NOT NULL DEFAULT now();
