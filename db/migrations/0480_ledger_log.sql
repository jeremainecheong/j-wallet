-- The sealed log: a Merkle tree over every journal, in the way Certificate Transparency logs are built (RFC 9162).
-- It stops nobody from changing the books. It makes a change show, to anyone who kept an earlier root.
-- How and why: docs/architecture/0023-the-books-are-sealed.md.
--
-- Core may add to it and read it, and nothing else: no UPDATE and no DELETE, except where it stands (progress),
-- which nobody has to trust.
USE jwallet;

CREATE SCHEMA IF NOT EXISTS ledger_log;

-- One log from its first entry for as long as its history holds. A new one starts only when that cannot be, because
-- the database was restored to an earlier moment or the signing key was replaced, and it says why.
CREATE TABLE IF NOT EXISTS ledger_log.logs (
  id         INT8 PRIMARY KEY,
  origin     STRING NOT NULL UNIQUE,
  -- P-256, as DER (SubjectPublicKeyInfo).
  public_key BYTES NOT NULL,
  reason     STRING NOT NULL,
  opened_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- One per journal, in the order they were sealed. The leaf is made of salted hashes, so it says nothing about the
-- journal to someone who does not have the salt. No foreign key to the journal: a missing one is for the check to find.
CREATE TABLE IF NOT EXISTS ledger_log.entries (
  log_id     INT8 NOT NULL REFERENCES ledger_log.logs (id),
  idx        INT8 NOT NULL CHECK (idx >= 0),
  journal_id UUID NOT NULL,
  salt       BYTES NOT NULL CHECK (length(salt) = 32),
  leaf       BYTES NOT NULL CHECK (length(leaf) = 32),
  PRIMARY KEY (log_id, idx),
  UNIQUE (journal_id, log_id)
);

-- Every full subtree of 256, 65,536, ... entries, so a proof reads a few hundred hashes however long the log is.
CREATE TABLE IF NOT EXISTS ledger_log.nodes (
  log_id INT8 NOT NULL REFERENCES ledger_log.logs (id),
  level  INT2 NOT NULL CHECK (level >= 1),
  idx    INT8 NOT NULL CHECK (idx >= 0),
  hash   BYTES NOT NULL CHECK (length(hash) = 32),
  PRIMARY KEY (log_id, level, idx)
);

-- What was signed: "the first <size> entries hash to <root>".
CREATE TABLE IF NOT EXISTS ledger_log.checkpoints (
  log_id    INT8 NOT NULL REFERENCES ledger_log.logs (id),
  size      INT8 NOT NULL CHECK (size > 0),
  root      BYTES NOT NULL CHECK (length(root) = 32),
  -- The signed text, as anyone gets to see it (c2sp.org/tlog-checkpoint).
  note      STRING NOT NULL,
  sealed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (log_id, size)
);

-- Where a checkpoint was put that we cannot take back.
CREATE TABLE IF NOT EXISTS ledger_log.publications (
  log_id       INT8 NOT NULL,
  size         INT8 NOT NULL,
  place        STRING NOT NULL CHECK (place IN ('REKOR')),
  -- What the place calls it, and what it answered.
  reference    STRING NOT NULL,
  receipt      JSONB NOT NULL,
  published_at TIMESTAMPTZ NOT NULL,
  PRIMARY KEY (log_id, size, place),
  FOREIGN KEY (log_id, size) REFERENCES ledger_log.checkpoints (log_id, size)
);

-- Where the sealing process (core's bin/ledger-log) got to.
CREATE TABLE IF NOT EXISTS ledger_log.progress (
  log_id    INT8 PRIMARY KEY REFERENCES ledger_log.logs (id),
  -- Every journal committed up to this moment of the database's clock is sealed, except those the walk has yet to reach.
  cursor    DECIMAL NOT NULL,
  cursor_at TIMESTAMPTZ NOT NULL,
  -- The walk goes through all journals by id: at first to seal what was there before the log, then once a day for any
  -- that were missed. NULL between two walks.
  walked_to UUID,
  walked_at TIMESTAMPTZ
);

GRANT USAGE ON SCHEMA ledger_log TO ruby_core, python_recon;
GRANT SELECT, INSERT ON ALL TABLES IN SCHEMA ledger_log TO ruby_core;
GRANT UPDATE ON ledger_log.progress TO ruby_core;
GRANT SELECT ON ALL TABLES IN SCHEMA ledger_log TO python_recon;

-- New journals reach the sealing process as a stream of ids from the database's own log of commits, so a payment does
-- nothing for it: no index, no message.
SET CLUSTER SETTING kv.rangefeed.enabled = true;
GRANT CHANGEFEED ON TABLE ledger.journals TO ruby_core;

-- The check of the log against the books is a run of its own.
ALTER TABLE recon.runs DROP CONSTRAINT IF EXISTS check_run_type;
ALTER TABLE recon.runs ADD CONSTRAINT check_run_type
  CHECK (run_type IN ('stripe_match', 'ledger_integrity', 'payout_statement', 'ledger_log'));

-- For the alerts (jwallet_monitor): how far behind the log is.
CREATE VIEW IF NOT EXISTS monitoring.ledger_log AS
  SELECT l.id AS log_id, l.opened_at, p.cursor_at, p.walked_at,
         (SELECT max(size) FROM ledger_log.checkpoints AS c WHERE c.log_id = l.id) AS size
    FROM ledger_log.logs AS l JOIN ledger_log.progress AS p ON p.log_id = l.id;
GRANT USAGE ON SCHEMA ledger_log TO monitor;
GRANT SELECT ON monitoring.ledger_log TO monitor;
