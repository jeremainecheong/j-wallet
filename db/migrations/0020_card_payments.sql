-- Card payments through Stripe (sandbox). A payment attempt is one Stripe
-- PaymentIntent; its id is the Stripe idempotency key prefix, so a retried
-- or lost request can never create a second charge. A captured attempt is
-- recorded as a payments.payments row with method CARD and one journal.
USE jwallet;

CREATE TABLE IF NOT EXISTS payments.payment_attempts (
  id                       UUID PRIMARY KEY,
  -- ORDER pays a merchant order; TOPUP funds a buyer wallet (top-ups thread).
  kind                     STRING NOT NULL DEFAULT 'ORDER' CHECK (kind IN ('ORDER', 'TOPUP')),
  order_id                 UUID REFERENCES orders.orders (id),
  wallet_id                UUID REFERENCES wallet.wallets (id),
  -- Set when the attempt is the card leg of a split funding plan.
  funding_plan_id          UUID,
  method                   STRING NOT NULL DEFAULT 'CARD' CHECK (method IN ('CARD')),
  -- automatic: authorize and capture at once (order intent CAPTURE).
  -- manual: authorize now, capture later (order intent AUTHORIZE).
  capture_method           STRING NOT NULL CHECK (capture_method IN ('automatic', 'manual')),
  amount                   INT8 NOT NULL CHECK (amount > 0),
  currency                 STRING(3) NOT NULL,
  stripe_payment_method_id STRING NOT NULL,
  stripe_customer_id       STRING,
  stripe_payment_intent_id STRING UNIQUE,
  -- Handed to the buyer's browser only to finish 3-D Secure.
  client_secret            STRING,
  -- PENDING: created, Stripe not yet answered. UNKNOWN: a Stripe call was
  -- lost; resolved only by lookup or webhook, never by a new attempt.
  status                   STRING NOT NULL DEFAULT 'PENDING' CHECK (status IN (
                             'PENDING', 'REQUIRES_ACTION', 'AUTHORIZED', 'CAPTURE_REQUESTED', 'CANCEL_REQUESTED',
                             'CAPTURED', 'DECLINED', 'FAILED', 'CANCELED', 'UNKNOWN')),
  amount_capturable        INT8 NOT NULL DEFAULT 0,
  failure_code             STRING,
  failure_message          STRING,
  unknown_reason           STRING,
  -- The status the attempt had when it became UNKNOWN, so a lookup that finds
  -- the PaymentIntent still authorized can resume a requested capture or void.
  unknown_from             STRING,
  created_at               TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at               TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT order_attempt_has_order CHECK (kind <> 'ORDER' OR order_id IS NOT NULL),
  INDEX payment_attempts_by_order (order_id, created_at),
  INDEX payment_attempts_by_status (status, updated_at)
);

-- At most one attempt per order may be in flight or captured, so a retry of
-- "pay this order" can never charge the card twice. Declined, failed and
-- canceled attempts leave the order free for another try.
CREATE UNIQUE INDEX IF NOT EXISTS payment_attempts_one_live_per_order
  ON payments.payment_attempts (order_id)
  WHERE status NOT IN ('DECLINED', 'FAILED', 'CANCELED');

-- A captured card attempt is a payment like a wallet one.
ALTER TABLE payments.payments DROP CONSTRAINT IF EXISTS check_method;
ALTER TABLE payments.payments ADD CONSTRAINT check_method CHECK (method IN ('WALLET', 'CARD'));
ALTER TABLE payments.payments ALTER COLUMN wallet_id DROP NOT NULL;
ALTER TABLE payments.payments ADD COLUMN IF NOT EXISTS payment_attempt_id UUID UNIQUE REFERENCES payments.payment_attempts (id);
ALTER TABLE payments.payments ADD COLUMN IF NOT EXISTS stripe_payment_intent_id STRING;
ALTER TABLE payments.payments ADD COLUMN IF NOT EXISTS stripe_charge_id STRING;
ALTER TABLE payments.payments ADD CONSTRAINT IF NOT EXISTS payment_method_source CHECK (
  (method = 'WALLET' AND wallet_id IS NOT NULL) OR (method = 'CARD' AND payment_attempt_id IS NOT NULL)
);

-- Card money becoming available in the platform's Stripe balance. Recon
-- mirrors Stripe balance transactions into recon.stripe_balance_txns; core
-- posts one journal per available charge, claimed here by Stripe's id.
CREATE TABLE IF NOT EXISTS payments.stripe_settlements (
  id             UUID PRIMARY KEY,
  stripe_txn_id  STRING NOT NULL UNIQUE,
  amount         INT8 NOT NULL,
  fee            INT8 NOT NULL,
  net            INT8 NOT NULL,
  currency       STRING(3) NOT NULL,
  -- Set in the same transaction as the claim.
  journal_id     UUID UNIQUE REFERENCES ledger.journals (id),
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
