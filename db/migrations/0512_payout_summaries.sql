-- What a large payout was made of, added up once. See Payouts::Statement.
USE jwallet;

CREATE TABLE IF NOT EXISTS funds.payout_summaries (
  payout_id  UUID PRIMARY KEY REFERENCES funds.payouts (id),
  -- The payout's own fee and what it gave back when this was made. When they change, it is made again.
  made_with  STRING NOT NULL,
  types      JSONB NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
