-- Savings pots: money a buyer sets aside from their own wallet, for a goal or
-- just out of the way, and round-ups that fill one with spare change.
--
-- A pot's money is the balance of its own ledger account, like a wallet's. It
-- is still the buyer's money and still stored value, so it counts towards what
-- a wallet may hold; it cannot be spent, sent or topped up without going
-- through the wallet, where limits and debts are checked.
USE jwallet;

CREATE TABLE IF NOT EXISTS wallet.pots (
  id                UUID PRIMARY KEY,
  wallet_id         UUID NOT NULL REFERENCES wallet.wallets (id),
  ledger_account_id UUID NOT NULL UNIQUE REFERENCES ledger.ledger_accounts (id),
  name              STRING NOT NULL CHECK (char_length(name) BETWEEN 1 AND 40),
  currency          STRING(3) NOT NULL,
  goal              INT8 CHECK (goal > 0),
  target_on         DATE,
  -- When it first held its goal. Cleared when the goal is raised.
  goal_reached_at   TIMESTAMPTZ,
  status            STRING NOT NULL DEFAULT 'OPEN' CHECK (status IN ('OPEN', 'CLOSED')),
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  closed_at         TIMESTAMPTZ,
  CHECK ((status = 'CLOSED') = (closed_at IS NOT NULL)),
  INDEX pots_by_wallet (wallet_id, created_at) STORING (ledger_account_id, status)
);

-- Why a pot's balance changed. Positive went in, negative came out.
CREATE TABLE IF NOT EXISTS wallet.pot_moves (
  id         UUID PRIMARY KEY,
  pot_id     UUID NOT NULL REFERENCES wallet.pots (id),
  amount     INT8 NOT NULL CHECK (amount <> 0),
  kind       STRING NOT NULL CHECK (kind IN ('BY_HAND', 'ROUND_UP', 'SCHEDULED', 'CLOSING')),
  -- ROUND_UP: how many purchases the change is from.
  purchases  INT8,
  journal_id UUID NOT NULL UNIQUE REFERENCES ledger.journals (id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX pot_moves_by_pot (pot_id, created_at DESC, id DESC)
);

-- "Round every purchase up to the next dollar and put the change in this pot."
-- Purchases up to counted_to have been rounded; the change from later ones
-- moves once a day, in one go.
CREATE TABLE IF NOT EXISTS wallet.round_ups (
  wallet_id  UUID PRIMARY KEY REFERENCES wallet.wallets (id),
  pot_id     UUID NOT NULL REFERENCES wallet.pots (id),
  multiple   INT8 NOT NULL DEFAULT 1 CHECK (multiple IN (1, 2, 5)),
  status     STRING NOT NULL DEFAULT 'ON' CHECK (status IN ('ON', 'OFF')),
  counted_to TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX round_ups_due (counted_to) WHERE status = 'ON'
);

GRANT SELECT ON wallet.pots TO mailer;
-- People name pots after private things. The ledger still shows staff the money.
REVOKE SELECT ON wallet.pots FROM ops_reader;
