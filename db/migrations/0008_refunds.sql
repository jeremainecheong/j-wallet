-- Refunds: money returned against a captured payment. Each refund is its own
-- record with its own ledger journal, linked to the payment it returns; a
-- payment may have several partial refunds that together never exceed it
-- (enforced by core under a lock on the payment row).
--
-- Wallet refunds complete in one transaction. Card refunds are PENDING until
-- Stripe confirms or rejects them: the request journal moves the amount from
-- the merchant to refund_in_transit, and the resolution journal either sends
-- it on to Stripe (SUCCEEDED) or returns it to the merchant (FAILED).
USE jwallet;

CREATE TABLE IF NOT EXISTS payments.refunds (
  id                    UUID PRIMARY KEY,
  payment_id            UUID NOT NULL REFERENCES payments.payments (id),
  order_id              UUID NOT NULL REFERENCES orders.orders (id),
  amount                INT8 NOT NULL CHECK (amount > 0),
  currency              STRING(3) NOT NULL,
  status                STRING NOT NULL CHECK (status IN ('PENDING', 'SUCCEEDED', 'FAILED')),
  reason                STRING NOT NULL DEFAULT '',
  failure_reason        STRING,
  -- Posted when the refund is created.
  journal_id            UUID NOT NULL UNIQUE REFERENCES ledger.journals (id),
  -- Card refunds only: posted when Stripe's outcome is known.
  resolution_journal_id UUID UNIQUE REFERENCES ledger.journals (id),
  stripe_refund_id      STRING UNIQUE,
  created_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
  completed_at          TIMESTAMPTZ,
  INDEX refunds_by_payment (payment_id, created_at),
  INDEX refunds_by_status (status, created_at),
  CHECK ((status = 'PENDING') = (completed_at IS NULL))
);
