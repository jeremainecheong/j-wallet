-- Rewards: a shop gives regulars something back for paying from their
-- jwallet balance, and pays for it itself.
--
-- A reward is the shop's own money. When a buyer earns one, that amount moves
-- from the shop's pending balance to its "rewards" ledger account, so what
-- buyers can spend is always already set aside. Spending a reward moves it
-- back to pending as part of the payment; expiry moves it back too. For every
-- shop, that account holds exactly the sum of its members' positive credit.
USE jwallet;

CREATE SCHEMA IF NOT EXISTS rewards;
GRANT ALL ON SCHEMA rewards TO ruby_core;
GRANT USAGE ON SCHEMA rewards TO ops_reader, python_recon;
ALTER DEFAULT PRIVILEGES IN SCHEMA rewards GRANT ALL ON TABLES TO ruby_core;
ALTER DEFAULT PRIVILEGES IN SCHEMA rewards GRANT SELECT ON TABLES TO ops_reader;

-- A shop's terms. Never changed once written: new terms are a new row, so
-- every visit keeps the terms it was made under.
CREATE TABLE IF NOT EXISTS rewards.programs (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id   UUID NOT NULL REFERENCES onboarding.merchants (id),
  kind          STRING NOT NULL CHECK (kind IN ('STAMPS', 'CASHBACK')),
  currency      STRING(3) NOT NULL,
  -- STAMPS: every Nth visit is on the shop, up to reward_amount.
  every         INT4 CHECK (every BETWEEN 3 AND 20),
  reward_amount INT8 CHECK (reward_amount > 0),
  -- CASHBACK: this share of what was paid, rounded down.
  percent_bps   INT4 CHECK (percent_bps BETWEEN 50 AND 2000),
  -- The least a visit must pay from the balance to earn anything.
  min_purchase  INT8 NOT NULL DEFAULT 0 CHECK (min_purchase >= 0),
  -- Rewards and stamps end this long after the last visit.
  expiry_months INT4 NOT NULL CHECK (expiry_months BETWEEN 1 AND 24),
  created_by    STRING NOT NULL,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  ended_at      TIMESTAMPTZ,
  CHECK ((kind = 'STAMPS') = (every IS NOT NULL AND reward_amount IS NOT NULL)),
  CHECK ((kind = 'CASHBACK') = (percent_bps IS NOT NULL)),
  -- A reward is never worth more than what has to be spent to earn it.
  CHECK (kind = 'CASHBACK' OR reward_amount <= min_purchase * (every - 1)),
  INDEX programs_by_merchant (merchant_id, created_at DESC)
);
CREATE UNIQUE INDEX IF NOT EXISTS programs_one_active ON rewards.programs (merchant_id) WHERE ended_at IS NULL;

-- Read with the merchant row on every payment, so shops without rewards pay
-- nothing for them. No foreign key back: programs already point here.
ALTER TABLE onboarding.merchants ADD COLUMN IF NOT EXISTS rewards_program_id UUID;

-- One buyer at one shop.
CREATE TABLE IF NOT EXISTS rewards.members (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id   UUID NOT NULL REFERENCES onboarding.merchants (id),
  buyer_id      UUID NOT NULL,
  currency      STRING(3) NOT NULL,
  stamps        INT4 NOT NULL DEFAULT 0 CHECK (stamps >= 0),
  -- What the buyer can spend here. Below zero after a refund took back a
  -- reward that was already spent: later rewards make it up first.
  credit        INT8 NOT NULL DEFAULT 0,
  expired       INT8 NOT NULL DEFAULT 0,
  visits        INT8 NOT NULL DEFAULT 0,
  last_visit_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at    TIMESTAMPTZ,
  -- When stamps and credit last ran out; refunds of older visits take nothing back.
  reset_at      TIMESTAMPTZ,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (merchant_id, buyer_id, currency),
  INDEX members_by_buyer (buyer_id, last_visit_at DESC),
  INDEX members_due (expires_at) WHERE credit != 0 OR stamps != 0
);

-- One payment from a balance at a shop with rewards: what it earned and used.
CREATE TABLE IF NOT EXISTS rewards.visits (
  payment_id  UUID PRIMARY KEY REFERENCES payments.payments (id),
  member_id   UUID NOT NULL REFERENCES rewards.members (id),
  merchant_id UUID NOT NULL,
  program_id  UUID REFERENCES rewards.programs (id),
  number      INT8 NOT NULL,
  paid        INT8 NOT NULL CHECK (paid >= 0),
  refunded    INT8 NOT NULL DEFAULT 0 CHECK (refunded BETWEEN 0 AND paid),
  used        INT8 NOT NULL DEFAULT 0 CHECK (used >= 0),
  restored    INT8 NOT NULL DEFAULT 0 CHECK (restored BETWEEN 0 AND used),
  stamps      INT4 NOT NULL DEFAULT 0 CHECK (stamps IN (0, 1)),
  earned      INT8 NOT NULL DEFAULT 0 CHECK (earned >= 0),
  taken_back  INT8 NOT NULL DEFAULT 0 CHECK (taken_back BETWEEN 0 AND earned),
  -- What the same payment would have cost the shop by card, less what it did cost.
  fee_saved   INT8 NOT NULL DEFAULT 0,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX visits_by_merchant (merchant_id, created_at) STORING (member_id, number, paid, refunded, used, restored, earned, fee_saved),
  INDEX visits_by_member (member_id, created_at DESC)
);

-- The part of a payment that a reward covered, and the part of a refund that
-- went back to it. The amount columns still say what the order was worth.
ALTER TABLE payments.payments ADD COLUMN IF NOT EXISTS reward_amount INT8 NOT NULL DEFAULT 0
  CHECK (reward_amount BETWEEN 0 AND amount);
ALTER TABLE payments.refunds ADD COLUMN IF NOT EXISTS reward_amount INT8 NOT NULL DEFAULT 0
  CHECK (reward_amount BETWEEN 0 AND amount);

-- A purchase a reward paid for in full moves nothing in the wallet, so the
-- buyer's history finds it here.
CREATE INDEX IF NOT EXISTS payments_all_reward ON payments.payments (wallet_id, created_at DESC)
  WHERE reward_amount = amount;

-- Reconciliation checks that the money set aside matches what buyers hold.
GRANT SELECT ON rewards.members TO python_recon;
