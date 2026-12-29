-- How a shop's bookkeeping program knows its accounts, so that files for it
-- import without retyping. One per shop: the owner or their bookkeeper sets it.
USE jwallet;

CREATE TABLE IF NOT EXISTS reports.books (
  merchant_id UUID PRIMARY KEY REFERENCES onboarding.merchants (id),
  program     STRING NOT NULL CHECK (program IN ('XERO', 'QUICKBOOKS')),
  -- {"SALES": "200", ...}: a code in Xero, a name in QuickBooks, by Reports::Journal::ACCOUNTS.
  accounts    JSONB NOT NULL,
  -- What the program calls "no tax", which every line of a Xero file must name.
  untaxed     STRING NOT NULL DEFAULT '',
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

GRANT SELECT, INSERT, UPDATE, DELETE ON reports.books TO ruby_core;
