-- Downloading and deleting your data, and how long each kind of data is kept
-- (ruby/core/packs/personal_data). Money records stay: what deletion removes
-- is what ties them to a person.
USE jwallet;

-- What a mailed code is for: signing in, or confirming something that a
-- signed-in browser alone should not be able to do.
ALTER TABLE identity.sign_in_codes ADD COLUMN IF NOT EXISTS purpose STRING NOT NULL DEFAULT 'sign_in';

-- Set once the person is gone from the account and only its id is left.
ALTER TABLE identity.buyer_accounts ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMPTZ;

CREATE SCHEMA IF NOT EXISTS personal_data;

CREATE TABLE IF NOT EXISTS personal_data.deletions (
  id                 UUID PRIMARY KEY,
  buyer_id           UUID NOT NULL REFERENCES identity.buyer_accounts (buyer_id),
  status             STRING NOT NULL DEFAULT 'SCHEDULED' CHECK (status IN ('SCHEDULED', 'CANCELLED', 'DONE')),
  requested_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  due_at             TIMESTAMPTZ NOT NULL,
  ended_at           TIMESTAMPTZ,
  -- What stood in the way when it was due, comma separated. It is tried again each day.
  held_by            STRING,
  -- Deleted at Stripe next, then cleared.
  stripe_customer_id STRING,
  CONSTRAINT ended_has_a_time CHECK ((status = 'SCHEDULED') = (ended_at IS NULL)),
  CONSTRAINT stripe_after_us CHECK (stripe_customer_id IS NULL OR status = 'DONE'),
  UNIQUE INDEX deletions_one_scheduled (buyer_id) WHERE status = 'SCHEDULED',
  INDEX deletions_due (due_at) WHERE status = 'SCHEDULED',
  INDEX deletions_at_stripe (ended_at) WHERE stripe_customer_id IS NOT NULL
);

-- Who a deleted account belonged to, encrypted, for as long as the law may
-- ask who made its payments. Read by administrators alone, each time on record.
CREATE TABLE IF NOT EXISTS personal_data.kept_identities (
  buyer_id    UUID PRIMARY KEY,
  facts       STRING NOT NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  erase_after TIMESTAMPTZ NOT NULL
);

-- One row for each rule in config/retention.yml.
CREATE TABLE IF NOT EXISTS personal_data.cleanups (
  rule          STRING PRIMARY KEY,
  ran_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  removed       INT8 NOT NULL DEFAULT 0,
  removed_total INT8 NOT NULL DEFAULT 0,
  -- It stopped at the most it may remove in one go, and carries on next time.
  more          BOOL NOT NULL DEFAULT false
);

GRANT USAGE ON SCHEMA personal_data TO ruby_core;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA personal_data TO ruby_core;

-- When staff opened an account, for its owner's download.
CREATE INDEX IF NOT EXISTS audit_events_by_target ON audit.events (target, occurred_at DESC) WHERE target IS NOT NULL;

-- Whatever was mailed to an address, or asked of it, goes with the account.
CREATE INDEX IF NOT EXISTS emails_by_recipient ON integration.emails (recipient);
CREATE INDEX IF NOT EXISTS payments_by_buyer ON payments.payments (buyer_id) WHERE buyer_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS payments_with_receipt_address ON payments.payments (created_at) WHERE receipt_email IS NOT NULL;
CREATE INDEX IF NOT EXISTS money_requests_by_payer ON wallet.money_requests (payer_email);
CREATE INDEX IF NOT EXISTS store_orders_by_buyer ON orders.store_orders (buyer_id) WHERE buyer_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS store_orders_by_email ON orders.store_orders (email) WHERE email IS NOT NULL;
-- An invoice belongs to the shop that wrote it and stays; whoever got it finds it in their download.
CREATE INDEX IF NOT EXISTS invoices_by_customer_email ON orders.invoices (customer_email) WHERE customer_email != '';

CREATE VIEW IF NOT EXISTS monitoring.data_cleanups AS SELECT rule, ran_at, removed_total FROM personal_data.cleanups;
GRANT USAGE ON SCHEMA personal_data TO monitor;
GRANT SELECT ON monitoring.data_cleanups TO monitor;
