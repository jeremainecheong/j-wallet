-- Subscriptions: a shop sells something that renews by itself, such as a
-- monthly coffee pass. Each period is paid with an ordinary order, so fees,
-- refunds, disputes, rewards and payouts need nothing of their own.
-- (What jwallet charges shops is in the billing schema.)
USE jwallet;

CREATE SCHEMA IF NOT EXISTS subscriptions;
GRANT ALL ON SCHEMA subscriptions TO ruby_core;
GRANT USAGE ON SCHEMA subscriptions TO ops_reader, monitor;
ALTER DEFAULT PRIVILEGES IN SCHEMA subscriptions GRANT ALL ON TABLES TO ruby_core;
ALTER DEFAULT PRIVILEGES IN SCHEMA subscriptions GRANT SELECT ON TABLES TO ops_reader;

-- What a shop offers. Its price, period and trial never change, so nobody who
-- joined can be charged anything but what they agreed to; a new price is a new plan.
CREATE TABLE IF NOT EXISTS subscriptions.plans (
  id             UUID PRIMARY KEY,
  -- The public part of the address, /join/<code>.
  code           STRING NOT NULL UNIQUE,
  merchant_id    UUID NOT NULL REFERENCES onboarding.merchants (id),
  name           STRING NOT NULL,
  description    STRING NOT NULL DEFAULT '',
  amount         INT8 NOT NULL CHECK (amount BETWEEN 100 AND 99999999),
  currency       STRING(3) NOT NULL,
  period_unit    STRING NOT NULL CHECK (period_unit IN ('WEEK', 'MONTH', 'YEAR')),
  period_count   INT4 NOT NULL CHECK (period_count BETWEEN 1 AND 12),
  trial_days     INT4 NOT NULL DEFAULT 0 CHECK (trial_days BETWEEN 0 AND 90),
  -- CLOSED: nobody new can join. ENDED: and those who have run out at the end of what they paid for.
  status         STRING NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE', 'CLOSED', 'ENDED')),
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX plans_by_merchant (merchant_id, created_at DESC)
);

-- One buyer on one plan.
--
--   JOINING    the first payment is with the card's bank
--   TRIALING   free until period_end
--   ACTIVE     paid until period_end
--   PAST_DUE   a renewal was refused; tried again until the charge's retry_until
--   PAUSED     nothing is charged until it is resumed
--   CANCELED   over
CREATE TABLE IF NOT EXISTS subscriptions.subscriptions (
  id             UUID PRIMARY KEY,
  plan_id        UUID NOT NULL REFERENCES subscriptions.plans (id),
  merchant_id    UUID NOT NULL REFERENCES onboarding.merchants (id),
  buyer_id       UUID NOT NULL REFERENCES identity.buyer_accounts (buyer_id),
  status         STRING NOT NULL CHECK (status IN ('JOINING', 'TRIALING', 'ACTIVE', 'PAST_DUE', 'PAUSED', 'CANCELED')),
  -- WALLET pays from the balance, and from card_id, if there is one, when the balance is too low.
  method         STRING NOT NULL CHECK (method IN ('WALLET', 'CARD')),
  card_id        UUID REFERENCES identity.saved_payment_methods (id),
  -- Period n begins at anchor_at + (n - anchor_number) periods, so a plan
  -- that renews on the 31st comes back to the 31st after February.
  anchor_at      TIMESTAMPTZ NOT NULL,
  anchor_number  INT4 NOT NULL DEFAULT 1,
  period_start   TIMESTAMPTZ NOT NULL,
  period_end     TIMESTAMPTZ NOT NULL,
  -- When core next has something to do here. NULL while a card payment is
  -- under way (its outcome sets it), while paused for good, and once over.
  due_at         TIMESTAMPTZ,
  -- Asked for, and taking effect at period_end.
  ends           BOOL NOT NULL DEFAULT false,
  pauses         BOOL NOT NULL DEFAULT false,
  resumes_at     TIMESTAMPTZ,
  -- Who ended or paused it. Only they can take it back.
  stopped_by     STRING CHECK (stopped_by IN ('BUYER', 'SHOP', 'JWALLET')),
  cancel_reason  STRING,
  canceled_at    TIMESTAMPTZ,
  -- The due_at the buyer has been reminded of.
  reminded_for   TIMESTAMPTZ,
  -- Set when it could not be handled and was put off for an hour. Watched by the monitor.
  set_aside_at   TIMESTAMPTZ,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT card_named CHECK (method = 'WALLET' OR card_id IS NOT NULL),
  CONSTRAINT stops_one_way CHECK (NOT (ends AND pauses)),
  CONSTRAINT canceled_is_over CHECK ((status = 'CANCELED') = (canceled_at IS NOT NULL) AND (status != 'CANCELED' OR due_at IS NULL)),
  INDEX subscriptions_due (due_at) STORING (merchant_id) WHERE due_at IS NOT NULL,
  INDEX subscriptions_by_merchant (merchant_id, created_at DESC),
  INDEX subscriptions_by_plan (plan_id, status),
  INDEX subscriptions_by_buyer (buyer_id, created_at DESC)
);
CREATE UNIQUE INDEX IF NOT EXISTS subscriptions_once ON subscriptions.subscriptions (plan_id, buyer_id) WHERE status != 'CANCELED';

-- One period to be paid for, by one order however often it is tried.
CREATE TABLE IF NOT EXISTS subscriptions.charges (
  id              UUID PRIMARY KEY,
  subscription_id UUID NOT NULL REFERENCES subscriptions.subscriptions (id),
  merchant_id     UUID NOT NULL,
  number          INT4 NOT NULL,
  period_start    TIMESTAMPTZ NOT NULL,
  period_end      TIMESTAMPTZ NOT NULL,
  amount          INT8 NOT NULL CHECK (amount > 0),
  currency        STRING(3) NOT NULL,
  order_id        UUID NOT NULL UNIQUE REFERENCES orders.orders (id),
  -- FAILED: given up, and its order voided.
  status          STRING NOT NULL DEFAULT 'OPEN' CHECK (status IN ('OPEN', 'PAID', 'FAILED')),
  -- Scheduled tries so far. The buyer's own "Pay now" does not count.
  tries           INT4 NOT NULL DEFAULT 0,
  -- When it is tried again by itself; NULL for not at all.
  next_try_at     TIMESTAMPTZ,
  retry_until     TIMESTAMPTZ NOT NULL,
  failure_code    STRING,
  paid_at         TIMESTAMPTZ,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK ((status = 'PAID') = (paid_at IS NOT NULL)),
  INDEX charges_paid (merchant_id, paid_at) STORING (amount, tries) WHERE status = 'PAID'
);
-- What makes it impossible to charge a period twice.
CREATE UNIQUE INDEX IF NOT EXISTS charges_once ON subscriptions.charges (subscription_id, number) WHERE status != 'FAILED';
-- A subscription has at most one charge being collected.
CREATE UNIQUE INDEX IF NOT EXISTS charges_one_open ON subscriptions.charges (subscription_id) WHERE status = 'OPEN';

-- Lets a payment's outcome find its subscription, in the payment's own transaction.
ALTER TABLE orders.orders ADD COLUMN IF NOT EXISTS subscription_charge_id UUID;

-- How a card is being used, which Stripe must be told: SETUP is a buyer paying
-- now and agreeing to later payments, RENEWAL is one of those, with nobody there.
ALTER TABLE payments.payment_attempts ADD COLUMN IF NOT EXISTS recurring STRING CHECK (recurring IN ('SETUP', 'RENEWAL'));

CREATE VIEW IF NOT EXISTS monitoring.subscriptions AS
  SELECT status, due_at, set_aside_at, created_at, canceled_at, cancel_reason FROM subscriptions.subscriptions;
GRANT SELECT ON monitoring.subscriptions TO monitor;
