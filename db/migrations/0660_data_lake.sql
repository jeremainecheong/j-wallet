-- What the data lake (python/lake, docs/architecture/0040) needs from this database: its own user, the
-- right to have changes of these tables sent to its storage, and a place for its catalog.
USE jwallet;

CREATE SCHEMA IF NOT EXISTS lake;
CREATE USER IF NOT EXISTS python_lake;
GRANT CONNECT ON DATABASE jwallet TO python_lake;
GRANT USAGE ON SCHEMA lake TO python_lake;
GRANT USAGE ON SCHEMA ledger, orders, payments, onboarding, integration TO python_lake;
GRANT SELECT, CHANGEFEED ON ledger.journals, ledger.postings, ledger.ledger_accounts, integration.outbox,
  orders.orders, payments.payments, payments.refunds, onboarding.merchants, wallet.wallets TO python_lake;

-- Where the changes are sent, with the storage's keys, is kept as a connection of its own making.
GRANT SYSTEM EXTERNALCONNECTION TO python_lake;

-- Iceberg's catalog: which file describes each table of the lake now. The names and columns are Iceberg's (its JdbcCatalog, V1).
-- It would make them itself, but on Kubernetes as a user who is gone an hour later and would own them.
CREATE TABLE IF NOT EXISTS lake.iceberg_tables (
  catalog_name               VARCHAR(255) NOT NULL,
  table_namespace            VARCHAR(255) NOT NULL,
  table_name                 VARCHAR(255) NOT NULL,
  metadata_location          VARCHAR(1000),
  previous_metadata_location VARCHAR(1000),
  iceberg_type               VARCHAR(5),
  PRIMARY KEY (catalog_name, table_namespace, table_name)
);
CREATE TABLE IF NOT EXISTS lake.iceberg_namespace_properties (
  catalog_name   VARCHAR(255) NOT NULL,
  namespace      VARCHAR(255) NOT NULL,
  property_key   VARCHAR(255) NOT NULL,
  property_value VARCHAR(1000),
  PRIMARY KEY (catalog_name, namespace, property_key)
);
GRANT SELECT, INSERT, UPDATE, DELETE ON lake.iceberg_tables, lake.iceberg_namespace_properties TO python_lake;

-- One loader at a time.
CREATE TABLE IF NOT EXISTS lake.lease (
  id     INT PRIMARY KEY CHECK (id = 1),
  holder STRING NOT NULL,
  until  TIMESTAMPTZ NOT NULL
);

-- Each time the lake has everything up to a moment on this database's clock, for all its tables at
-- once: which snapshot of each to read. A reader takes the newest row, so it never sees half a load.
CREATE TABLE IF NOT EXISTS lake.cuts (
  cut          DECIMAL PRIMARY KEY,
  snapshots    JSONB NOT NULL,
  rows_added   JSONB NOT NULL,
  published_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- When the database itself starts over (a restore, the demo's button), so must the lake. Whoever does that sets a
-- new `began`; the loader throws its copy away, sets `made` to the same and reads everything again.
CREATE TABLE IF NOT EXISTS lake.beginning (
  id    INT PRIMARY KEY CHECK (id = 1),
  began UUID NOT NULL DEFAULT gen_random_uuid(),
  made  UUID
);
INSERT INTO lake.beginning (id) VALUES (1) ON CONFLICT DO NOTHING;
GRANT SELECT, UPDATE ON lake.beginning TO python_lake;

-- What a comparison of the whole lake with this database found.
CREATE TABLE IF NOT EXISTS lake.checks (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  cut         DECIMAL NOT NULL,
  rows_read   INT8 NOT NULL,
  differences JSONB NOT NULL,
  checked_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX checks_newest (checked_at DESC)
);
GRANT SELECT, INSERT, UPDATE, DELETE ON lake.lease, lake.cuts, lake.checks TO python_lake;

-- Every id of the people who left, so that the lake can take them out as well. A view, because the
-- tables under it say who everybody is, and the lake must not be able to ask that.
CREATE INDEX IF NOT EXISTS buyer_accounts_deleted ON identity.buyer_accounts (deleted_at) WHERE deleted_at IS NOT NULL;
CREATE VIEW IF NOT EXISTS lake.gone AS
  SELECT a.buyer_id AS person, a.deleted_at FROM identity.buyer_accounts a WHERE a.deleted_at IS NOT NULL
  UNION ALL
  SELECT w.id, a.deleted_at FROM identity.buyer_accounts a JOIN wallet.wallets w ON w.owner_id = a.buyer_id
   WHERE a.deleted_at IS NOT NULL;
GRANT SELECT ON lake.gone TO python_lake;
-- Only so that the view finds its tables. They stay closed to it.
GRANT USAGE ON SCHEMA identity, wallet TO python_lake;
