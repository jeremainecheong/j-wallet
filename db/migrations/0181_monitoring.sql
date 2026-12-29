-- What the money monitor (python/packages/jwallet_monitor) may read.
--
-- The monitor role sees only these views: ids, states, amounts and times.
-- Payloads, evidence, card and buyer details stay out of reach, because a
-- monitoring system is a wide audience. Views read their tables with their
-- owner's rights, so the role has no SELECT on the money tables themselves;
-- CockroachDB still wants USAGE on the schemas behind a view.
USE jwallet;

CREATE SCHEMA IF NOT EXISTS monitoring;

-- A balance is its row plus its shards (0160).
CREATE VIEW IF NOT EXISTS monitoring.balances AS
  SELECT a.owner_type, a.purpose, a.currency, a.non_negative, (b.amount + COALESCE(s.amount, 0))::INT8 AS amount
    FROM ledger.balances AS b
    JOIN ledger.ledger_accounts AS a ON a.id = b.ledger_account_id
    LEFT JOIN (SELECT ledger_account_id, sum(amount) AS amount FROM ledger.balance_shards GROUP BY ledger_account_id) AS s
           ON s.ledger_account_id = b.ledger_account_id;

CREATE VIEW IF NOT EXISTS monitoring.recon_runs AS
  SELECT id, run_type, status, created_at, claimed_at, finished_at FROM recon.runs;

CREATE VIEW IF NOT EXISTS monitoring.recon_exceptions AS
  SELECT kind, COALESCE(source, 'ledger') AS source, amount_minor, currency, opened_at, resolved_at
    FROM recon.exceptions;

CREATE VIEW IF NOT EXISTS monitoring.payment_attempts AS
  SELECT kind, status, amount, currency, created_at, updated_at FROM payments.payment_attempts;

CREATE VIEW IF NOT EXISTS monitoring.refunds AS
  SELECT status, amount, currency, created_at, completed_at FROM payments.refunds;

CREATE VIEW IF NOT EXISTS monitoring.payouts AS
  SELECT status, amount, currency, created_at, updated_at FROM funds.payouts;

CREATE VIEW IF NOT EXISTS monitoring.disputes AS
  SELECT status, amount, currency, evidence_due_by, evidence_submitted_at, closed_at FROM cases.disputes;

CREATE VIEW IF NOT EXISTS monitoring.stripe_events AS
  SELECT type, received_at, applied_at FROM integration.stripe_events;

CREATE VIEW IF NOT EXISTS monitoring.webhook_deliveries AS
  SELECT status, attempts, created_at, next_attempt_at, last_attempt_at FROM integration.merchant_webhook_deliveries;

CREATE VIEW IF NOT EXISTS monitoring.emails AS
  SELECT template, status, attempts, created_at, next_attempt_at FROM integration.emails;

-- Unapplied events are few, but finding them must not scan every event ever
-- received. The bridge's sweeper runs the same query each minute.
CREATE INDEX IF NOT EXISTS stripe_events_unapplied ON integration.stripe_events (received_at) WHERE applied_at IS NULL;

CREATE USER IF NOT EXISTS monitor;
GRANT CONNECT ON DATABASE jwallet TO monitor;
GRANT USAGE ON SCHEMA monitoring, ledger, recon, payments, funds, cases, integration TO monitor;
GRANT SELECT ON ALL TABLES IN SCHEMA monitoring TO monitor;
ALTER DEFAULT PRIVILEGES IN SCHEMA monitoring GRANT SELECT ON TABLES TO monitor;
