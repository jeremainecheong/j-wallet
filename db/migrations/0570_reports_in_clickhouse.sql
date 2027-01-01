-- How far ClickHouse has got with the ledger, so that a report can take what it has and ask the
-- ledger for the rest (docs/architecture/0032).
USE jwallet;

-- A start from nothing: each has a database of its own in ClickHouse, jwallet_reports_<epoch>.
-- The newest one with the version of the code that asks is the one in use.
CREATE TABLE IF NOT EXISTS reports.epochs (
  epoch      INT8 PRIMARY KEY,
  version    INT4 NOT NULL,
  reason     STRING NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- What of the Kafka topic is in ClickHouse. Everything committed up to `resolved`, on the
-- database's own clock, came before next_offset. Written after ClickHouse has the rows.
CREATE TABLE IF NOT EXISTS reports.positions (
  epoch       INT8 NOT NULL REFERENCES reports.epochs (epoch) ON DELETE CASCADE,
  part        INT4 NOT NULL,
  next_offset INT8 NOT NULL,
  resolved    DECIMAL NOT NULL DEFAULT 0,
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (epoch, part)
);
-- One row, written every few seconds.
ALTER TABLE reports.positions CONFIGURE ZONE USING gc.ttlseconds = 600;

-- The shops whose past is in ClickHouse, as it was at the moment `through`. A shop without a row gets its
-- reports from CockroachDB. So does one that was wrong: `through` is the largest INT8 while it is being emptied, and
-- minus the moment it was empty until it is loaded again.
CREATE TABLE IF NOT EXISTS reports.loads (
  epoch       INT8 NOT NULL REFERENCES reports.epochs (epoch) ON DELETE CASCADE,
  merchant_id UUID NOT NULL REFERENCES onboarding.merchants (id),
  through     DECIMAL NOT NULL,
  checked_at  TIMESTAMPTZ,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (epoch, merchant_id),
  INDEX loads_to_check (epoch, checked_at),
  INDEX loads_by_merchant (merchant_id)
);

-- Only this one address, instead of the right to send data anywhere.
CREATE EXTERNAL CONNECTION IF NOT EXISTS journals_topic AS 'kafka://kafka:19092?topic_name=jwallet.journals.v1';
GRANT USAGE ON EXTERNAL CONNECTION journals_topic TO ruby_core;
