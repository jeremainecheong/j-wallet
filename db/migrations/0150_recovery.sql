-- What the recovery sweeps need to find unfinished money work and finish it.
USE jwallet;

-- The Temporal workflow that carries a payout, so a payout whose workflow
-- died can be resumed under the same id. A second payout workflow for the
-- same payout could then never run beside the first.
ALTER TABLE funds.payouts ADD COLUMN IF NOT EXISTS workflow_id STRING;

-- Until now the id lived only in the idempotency record of payouts.create.
UPDATE funds.payouts AS p SET workflow_id = r.idem_key
  FROM integration.idempotency_requests AS r
 WHERE r.operation = 'payouts.create' AND r.response->>'payout_id' = p.id::STRING AND p.workflow_id IS NULL;

-- A refund Stripe had confirmed can still bounce days later (the buyer's bank
-- sends the money back). The journal that returns it to the merchant is kept
-- beside the one that recorded the success.
ALTER TABLE payments.refunds ADD COLUMN IF NOT EXISTS return_journal_id UUID UNIQUE REFERENCES ledger.journals (id);

-- An event that keeps failing is retried less and less often instead of every
-- minute, so it can never crowd newer events out of the sweep.
ALTER TABLE integration.stripe_events ADD COLUMN IF NOT EXISTS dispatch_attempts INT4 NOT NULL DEFAULT 0;
ALTER TABLE integration.stripe_events ADD COLUMN IF NOT EXISTS next_dispatch_at TIMESTAMPTZ;
-- 'webhook' (Stripe delivered it) or 'backfill' (Stripe never did; we fetched it).
ALTER TABLE integration.stripe_events ADD COLUMN IF NOT EXISTS source STRING NOT NULL DEFAULT 'webhook';
CREATE INDEX IF NOT EXISTS stripe_events_unapplied
  ON integration.stripe_events (dispatch_attempts, received_at) WHERE applied_at IS NULL;

-- How far Stripe's event list has been compared with integration.stripe_events.
CREATE TABLE IF NOT EXISTS integration.stripe_event_backfills (
  scope           STRING PRIMARY KEY,
  checked_through TIMESTAMPTZ NOT NULL,
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Approved plans nobody executed, for the sweep that reopens their orders.
CREATE INDEX IF NOT EXISTS funding_plans_unexecuted ON orders.funding_plans (approved_at) WHERE status = 'APPROVED';
