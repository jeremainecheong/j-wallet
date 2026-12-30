-- Moving one shop between two separate CockroachDB clusters while it takes
-- payments (docs/architecture/0023). Both clusters have these tables.
USE jwallet;

-- Whether this database may take money for the shop. Every payment, order and
-- refund reads this row FOR SHARE anyway, so the check costs nothing, and
-- closing the gate waits for the payments that are under way.
-- At most one cluster says true for a shop.
ALTER TABLE onboarding.merchants ADD COLUMN IF NOT EXISTS lives_here BOOL NOT NULL DEFAULT true;
-- Sweeps leave out the few shops that live elsewhere.
CREATE INDEX IF NOT EXISTS merchants_elsewhere ON onboarding.merchants (id) WHERE NOT lives_here;

CREATE SCHEMA IF NOT EXISTS placement;
GRANT ALL ON SCHEMA placement TO ruby_core;
ALTER DEFAULT PRIVILEGES IN SCHEMA placement GRANT ALL ON TABLES TO ruby_core;

-- The gate's own memory. A switch gives both clusters its number: the one that
-- closes keeps moving_to, the one that opens clears it. Whoever undoes a switch
-- takes the number on the other side first, so a late opening finds it gone.
CREATE TABLE IF NOT EXISTS placement.gates (
  merchant_id UUID PRIMARY KEY REFERENCES onboarding.merchants (id),
  version     INT8 NOT NULL DEFAULT 0,
  moving_to   STRING,
  changed_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Home cluster only: which shops the mover looks after and where they should be.
CREATE TABLE IF NOT EXISTS placement.shops (
  merchant_id UUID PRIMARY KEY REFERENCES onboarding.merchants (id),
  cluster     STRING NOT NULL,              -- the cluster that is not home
  wanted      STRING NOT NULL,              -- 'home' or that cluster
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- On the side that is written to: how far a copy has come, on the clock of the
-- cluster it is copied from. Changes in the same transaction as the rows.
CREATE TABLE IF NOT EXISTS placement.copies (
  merchant_id UUID NOT NULL,
  part        STRING NOT NULL CHECK (part IN ('settings', 'sales', 'import')),
  through     DECIMAL NOT NULL,
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (merchant_id, part)
);

-- Home cluster only: one row for every switch, with what it took.
CREATE TABLE IF NOT EXISTS placement.switches (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id UUID NOT NULL,
  from_cluster STRING NOT NULL,
  to_cluster  STRING NOT NULL,
  outcome     STRING NOT NULL CHECK (outcome IN ('SWITCHED', 'UNDONE')),
  closed_ms   INT8 NOT NULL,                -- how long no cluster took payments
  detail      JSONB NOT NULL DEFAULT '{}',
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX switches_by_time (created_at DESC)
);

-- Home cluster only: a wallet's money on its way to pay a shop elsewhere. SENT
-- until it is known whether the other cluster took it.
CREATE TABLE IF NOT EXISTS placement.crossings (
  id          UUID PRIMARY KEY,
  actor       STRING NOT NULL,
  idem_key    STRING NOT NULL,
  fingerprint BYTES NOT NULL,
  cluster     STRING NOT NULL,
  order_id    UUID NOT NULL,
  wallet_id   UUID NOT NULL,
  merchant_id UUID NOT NULL,
  amount      INT8 NOT NULL CHECK (amount >= 0),
  reward      INT8 NOT NULL DEFAULT 0 CHECK (reward >= 0),
  due         INT8 NOT NULL,
  currency    STRING(3) NOT NULL,
  status      STRING NOT NULL DEFAULT 'SENT' CHECK (status IN ('SENT', 'PAID', 'RETURNED')),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  settled_at  TIMESTAMPTZ,
  UNIQUE INDEX crossings_one_under_way (actor, idem_key) WHERE status = 'SENT',
  INDEX crossings_to_settle (created_at) WHERE status = 'SENT'
);

-- Money for a wallet that a refund left on the other cluster. The row there is
-- the promise, the row at home (same id) says it was kept.
CREATE TABLE IF NOT EXISTS placement.homecomings (
  id          UUID PRIMARY KEY,
  wallet_id   UUID NOT NULL,
  amount      INT8 NOT NULL CHECK (amount > 0),
  currency    STRING(3) NOT NULL,
  arrived_at  TIMESTAMPTZ,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX homecomings_under_way (created_at) WHERE arrived_at IS NULL
);

-- The mover follows these as they change.
GRANT CHANGEFEED ON TABLE onboarding.merchants, onboarding.connected_accounts, onboarding.restrictions, rewards.programs,
  rewards.members, rewards.visits, ledger.ledger_accounts, ledger.journals, ledger.postings, ledger.balances,
  ledger.balance_shards, funds.releases, funds.release_items, orders.orders, orders.order_lines, payments.payments,
  payments.refunds, integration.idempotency_requests TO ruby_core;
