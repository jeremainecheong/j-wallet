-- Patterns that no single fraud check can see, because each part of them is
-- harmless: stolen cards tried once at each shop, money passed along from one
-- account to the next. Flink finds them across all payments as they happen
-- (python/fraud_watch) and core reads the ones that still hold with every check.
USE jwallet;

CREATE TABLE IF NOT EXISTS risk.findings (
  pattern     STRING NOT NULL,
  -- What value is: a customer's id, a network's keyed hash, or for guests the currency.
  kind        STRING NOT NULL CHECK (kind IN ('buyer', 'address', 'guests')),
  value       STRING NOT NULL,
  -- One row for each pattern around the same person or place, the latest. So
  -- hearing of it twice, or out of order, changes nothing.
  first_at    TIMESTAMPTZ NOT NULL,
  seen_at     TIMESTAMPTZ NOT NULL,
  -- Until when checks heed it.
  expires_at  TIMESTAMPTZ NOT NULL,
  -- How many people, how much money, and the checks it is made of.
  evidence    JSONB NOT NULL DEFAULT '{}',
  received_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (pattern, kind, value),
  INDEX findings_by_expiry (expires_at DESC) STORING (seen_at, evidence),
  INDEX findings_by_time (seen_at DESC)
);
-- The rights come with the schema (0380): core writes, the ops console reads.

CREATE VIEW IF NOT EXISTS monitoring.risk_findings AS
  SELECT pattern, seen_at, received_at, expires_at FROM risk.findings;
GRANT SELECT ON monitoring.risk_findings TO monitor;
