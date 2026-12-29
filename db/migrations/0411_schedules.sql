-- Planned payments: "send Tom $450 on the 1st of every month", "put $50 in
-- the Lisbon pot every Friday". A schedule says what should happen and when it
-- is next due; schedule_runs has one row for each date that came round.
USE jwallet;

CREATE TABLE IF NOT EXISTS wallet.schedules (
  id           UUID PRIMARY KEY,
  wallet_id    UUID NOT NULL REFERENCES wallet.wallets (id),
  -- Another person's wallet, or one of the owner's own pots.
  to_wallet_id UUID REFERENCES wallet.wallets (id),
  pot_id       UUID REFERENCES wallet.pots (id),
  amount       INT8 NOT NULL CHECK (amount > 0),
  currency     STRING(3) NOT NULL,
  note         STRING NOT NULL DEFAULT '' CHECK (char_length(note) <= 80),
  every        STRING NOT NULL CHECK (every IN ('ONCE', 'WEEK', 'FORTNIGHT', 'MONTH')),
  -- Every date is counted from this one, so the 31st stays the 31st after a February.
  first_on     DATE NOT NULL,
  until_on     DATE,
  -- Where the owner lives: money moves at nine in the morning there.
  time_zone    STRING NOT NULL,
  -- The next date, and the moment that is. Null when there is none.
  next_on      DATE,
  next_at      TIMESTAMPTZ,
  -- Set while a date that failed is being tried again.
  retry_at     TIMESTAMPTZ,
  -- The date the owner was told about ahead of time that money is short.
  warned_for   DATE,
  -- Dates missed in a row, and why the last one was.
  misses       INT4 NOT NULL DEFAULT 0,
  missed_why   STRING,
  status       STRING NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE', 'PAUSED', 'ENDED')),
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT one_destination CHECK ((to_wallet_id IS NULL) <> (pot_id IS NULL)),
  CONSTRAINT not_to_itself CHECK (to_wallet_id <> wallet_id),
  CONSTRAINT active_is_due CHECK ((next_on IS NULL) = (next_at IS NULL) AND (status <> 'ACTIVE' OR next_on IS NOT NULL)),
  INDEX schedules_by_wallet (wallet_id, created_at),
  INDEX schedules_by_pot (pot_id),
  INDEX schedules_due (next_at) STORING (retry_at, warned_for) WHERE status = 'ACTIVE'
);

-- The primary key is what makes one date pay once.
CREATE TABLE IF NOT EXISTS wallet.schedule_runs (
  schedule_id UUID NOT NULL REFERENCES wallet.schedules (id),
  due_on      DATE NOT NULL,
  status      STRING NOT NULL CHECK (status IN ('DONE', 'MISSED', 'SKIPPED')),
  amount      INT8 NOT NULL,
  -- As it was that day; the schedule's own may have changed since.
  note        STRING NOT NULL DEFAULT '',
  transfer_id UUID UNIQUE REFERENCES wallet.transfers (id),
  why         STRING,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (schedule_id, due_on)
);

GRANT SELECT ON wallet.schedules, wallet.schedule_runs TO mailer;
-- Notes are as private as pot names.
REVOKE SELECT ON wallet.schedules, wallet.schedule_runs FROM ops_reader;
