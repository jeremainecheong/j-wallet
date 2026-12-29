-- Asking people for money and splitting bills. An ask is what one person made
-- ("Dinner, 120.00, 30.00 of it mine"); a money request is one other person's
-- share of it. Paying a request is an ordinary wallet transfer: these tables
-- say why it happened and hold no money.
USE jwallet;

CREATE TABLE IF NOT EXISTS wallet.asks (
  id            UUID PRIMARY KEY,
  requester_id  UUID NOT NULL REFERENCES identity.buyer_accounts (buyer_id),
  currency      STRING(3) NOT NULL,
  -- The whole bill, and the part the asker covers. The requests add up to the
  -- rest exactly; core checks that before writing either.
  total         INT8 NOT NULL CHECK (total > 0),
  own_share     INT8 NOT NULL DEFAULT 0 CHECK (own_share >= 0 AND own_share < total),
  note          STRING NOT NULL DEFAULT '',
  -- Set when the bill is a shop payment the asker made.
  order_id      UUID REFERENCES orders.orders (id),
  merchant_name STRING,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX asks_by_requester (requester_id, created_at DESC, id DESC),
  INDEX asks_by_order (order_id) WHERE order_id IS NOT NULL
);

CREATE TABLE IF NOT EXISTS wallet.money_requests (
  id           UUID PRIMARY KEY,
  ask_id       UUID NOT NULL REFERENCES wallet.asks (id),
  requester_id UUID NOT NULL,
  -- People are asked by address, lowercased, so someone without an account
  -- finds the request waiting when they first sign in with it.
  payer_email  STRING NOT NULL,
  amount       INT8 NOT NULL CHECK (amount > 0),
  currency     STRING(3) NOT NULL,
  -- An OPEN request past expires_at can no longer be paid and reads as
  -- expired; nothing has to run for that to be true.
  -- SETTLED: the asker says they were paid some other way.
  status       STRING NOT NULL DEFAULT 'OPEN' CHECK (status IN ('OPEN', 'PAID', 'DECLINED', 'CANCELED', 'SETTLED')),
  transfer_id  UUID UNIQUE REFERENCES wallet.transfers (id),
  reminders    INT4 NOT NULL DEFAULT 0,
  reminded_at  TIMESTAMPTZ,
  expires_at   TIMESTAMPTZ NOT NULL,
  resolved_at  TIMESTAMPTZ,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (ask_id, payer_email),
  CONSTRAINT paid_by_a_transfer CHECK ((status = 'PAID') = (transfer_id IS NOT NULL)),
  CONSTRAINT resolved_once CHECK ((status = 'OPEN') = (resolved_at IS NULL)),
  INDEX money_requests_by_requester (requester_id, created_at DESC)
);

CREATE INDEX IF NOT EXISTS money_requests_waiting ON wallet.money_requests (payer_email, created_at DESC)
  STORING (requester_id, amount, expires_at) WHERE status = 'OPEN';

-- Whose requests someone never wants to see. The asker is not told.
CREATE TABLE IF NOT EXISTS wallet.request_blocks (
  email        STRING NOT NULL,
  requester_id UUID NOT NULL REFERENCES identity.buyer_accounts (buyer_id),
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (email, requester_id)
);

GRANT SELECT ON wallet.asks, wallet.money_requests, wallet.request_blocks TO mailer;
-- Addresses of people who may not even have an account: not for the ops console.
REVOKE SELECT ON wallet.money_requests, wallet.request_blocks FROM ops_reader;
