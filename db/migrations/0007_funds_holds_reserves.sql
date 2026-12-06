-- Merchant holds and reserves. A merchant's money in a currency sits in four
-- ledger accounts, all owned by the funds module (owner_type 'merchant'):
--
--   pending    credited by payments, not yet released to the merchant
--   available  may be paid out; never negative
--   held       kept back by a hold (risk review, dispute); never negative
--   reserve    kept back against future exposure; never negative
--
-- A hold or reserve moves money into held or reserve with a
-- journal, and its release moves it back with another. Nothing here is a fee
-- or a debit: the merchant's total position does not change. These tables
-- record why each amount is unavailable and when it may be released.
USE jwallet;

-- Rolling reserve terms per merchant: when pending funds are released, this
-- share is kept in reserve for reserve_days before it becomes available.
CREATE TABLE IF NOT EXISTS funds.reserve_policies (
  merchant_id  UUID PRIMARY KEY REFERENCES onboarding.merchants (id),
  reserve_bps  INT4 NOT NULL CHECK (reserve_bps BETWEEN 0 AND 10000),
  reserve_days INT4 NOT NULL CHECK (reserve_days BETWEEN 0 AND 365),
  updated_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- One release of pending funds to the merchant: gross amount, the part kept
-- in a rolling reserve, and the journal that moved them.
CREATE TABLE IF NOT EXISTS funds.releases (
  id          UUID PRIMARY KEY,
  merchant_id UUID NOT NULL REFERENCES onboarding.merchants (id),
  amount      INT8 NOT NULL CHECK (amount > 0),
  reserved    INT8 NOT NULL CHECK (reserved >= 0 AND reserved <= amount),
  currency    STRING(3) NOT NULL,
  journal_id  UUID NOT NULL UNIQUE REFERENCES ledger.journals (id),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX releases_by_merchant (merchant_id, created_at)
);

-- The pending postings a release covers, so a release (and a payout built
-- on it) can be traced back to the payments and refunds behind it. A posting
-- is released at most once.
CREATE TABLE IF NOT EXISTS funds.release_items (
  posting_id UUID PRIMARY KEY REFERENCES ledger.postings (id),
  release_id UUID NOT NULL REFERENCES funds.releases (id),
  INDEX release_items_by_release (release_id)
);

-- Holds and reserves. Each is placed by one journal and ended, in full, by
-- another: RELEASED gives the money back to where it came from, CONSUMED
-- (a lost dispute) sends it out of the merchant's accounts. A hold takes
-- from available first and the rest from pending, which may go negative;
-- from_available + from_pending = amount records the split for the release.
-- reference_type/reference_id name what caused it (a dispute, a release).
CREATE TABLE IF NOT EXISTS funds.holds (
  id                 UUID PRIMARY KEY,
  merchant_id        UUID NOT NULL REFERENCES onboarding.merchants (id),
  kind               STRING NOT NULL CHECK (kind IN ('HOLD', 'RESERVE')),
  amount             INT8 NOT NULL CHECK (amount > 0),
  currency           STRING(3) NOT NULL,
  from_available     INT8 NOT NULL CHECK (from_available >= 0),
  from_pending       INT8 NOT NULL CHECK (from_pending >= 0),
  reason             STRING NOT NULL,
  reference_type     STRING,
  reference_id       UUID,
  status             STRING NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE', 'RELEASED', 'CONSUMED')),
  -- When a reserve may be released by the scheduled job. NULL: only an
  -- explicit release ends it.
  release_after      TIMESTAMPTZ,
  place_journal_id   UUID NOT NULL REFERENCES ledger.journals (id),
  -- The journal that released or consumed it.
  end_journal_id     UUID UNIQUE REFERENCES ledger.journals (id),
  created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  ended_at           TIMESTAMPTZ,
  CHECK (from_available + from_pending = amount),
  CHECK ((status = 'ACTIVE') = (end_journal_id IS NULL)),
  CHECK ((status = 'ACTIVE') = (ended_at IS NULL)),
  INDEX holds_by_merchant (merchant_id, currency, status, created_at),
  INDEX holds_due (status, release_after) WHERE release_after IS NOT NULL
);

-- One hold per cause (a dispute holds once; a release reserves once).
CREATE UNIQUE INDEX IF NOT EXISTS holds_one_per_reference
  ON funds.holds (reference_type, reference_id, kind) WHERE reference_id IS NOT NULL;
