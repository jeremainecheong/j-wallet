-- Payouts a shop asks for itself: part or all of its balance, at once for a
-- fee or the usual way for free, and a choice of when the regular ones run.
USE jwallet;

-- amount is what reaches the bank. A payout takes from the balance
--   amount + fee + waived_fee
-- and claims whole postings, so the part of the last one it did not need
-- goes straight back as `remainder`, for a later payout to claim.
--
-- The fee is earned only when the money lands. An instant payout the bank
-- cannot take becomes a standard one: its fee goes back to the balance
-- (waived_fee) and `method` changes while requested_method does not.
ALTER TABLE funds.payouts ADD COLUMN IF NOT EXISTS method STRING NOT NULL DEFAULT 'STANDARD'
  CHECK (method IN ('STANDARD', 'INSTANT'));
ALTER TABLE funds.payouts ADD COLUMN IF NOT EXISTS requested_method STRING NOT NULL DEFAULT 'STANDARD'
  CHECK (requested_method IN ('STANDARD', 'INSTANT'));
ALTER TABLE funds.payouts ADD COLUMN IF NOT EXISTS origin STRING NOT NULL DEFAULT 'SCHEDULE'
  CHECK (origin IN ('SCHEDULE', 'REQUEST'));
-- The team member who asked, for origin REQUEST.
ALTER TABLE funds.payouts ADD COLUMN IF NOT EXISTS requested_by UUID;
ALTER TABLE funds.payouts ADD COLUMN IF NOT EXISTS fee INT8 NOT NULL DEFAULT 0 CHECK (fee >= 0);
ALTER TABLE funds.payouts ADD COLUMN IF NOT EXISTS waived_fee INT8 NOT NULL DEFAULT 0 CHECK (waived_fee >= 0);
ALTER TABLE funds.payouts ADD COLUMN IF NOT EXISTS waive_journal_id UUID;
ALTER TABLE funds.payouts ADD COLUMN IF NOT EXISTS remainder INT8 NOT NULL DEFAULT 0 CHECK (remainder >= 0);
ALTER TABLE funds.payouts ADD COLUMN IF NOT EXISTS remainder_journal_id UUID;
-- The bank account it goes to, as it was when the payout was made.
ALTER TABLE funds.payouts ADD COLUMN IF NOT EXISTS bank_account_id STRING;
ALTER TABLE funds.payouts ADD COLUMN IF NOT EXISTS bank_name STRING;
ALTER TABLE funds.payouts ADD COLUMN IF NOT EXISTS bank_last4 STRING;
ALTER TABLE funds.payouts ADD COLUMN IF NOT EXISTS estimated_arrival TIMESTAMPTZ;
-- The instant attempt that did not work out, if there was one at Stripe.
ALTER TABLE funds.payouts ADD COLUMN IF NOT EXISTS instant_payout_id STRING;
ALTER TABLE funds.payouts ADD COLUMN IF NOT EXISTS instant_failure_code STRING;
ALTER TABLE funds.payouts ADD COLUMN IF NOT EXISTS downgraded_at TIMESTAMPTZ;

-- When a shop's regular payouts run. No row means every day.
CREATE TABLE IF NOT EXISTS funds.payout_schedules (
  merchant_id  UUID PRIMARY KEY REFERENCES onboarding.merchants (id),
  frequency    STRING NOT NULL CHECK (frequency IN ('DAILY', 'WEEKLY', 'MONTHLY', 'MANUAL')),
  -- 1 is Monday, 7 is Sunday.
  weekday      INT4 CHECK (weekday BETWEEN 1 AND 7),
  -- 31 means the last day, whichever that is.
  day_of_month INT4 CHECK (day_of_month BETWEEN 1 AND 28 OR day_of_month = 31),
  updated_by   UUID,
  updated_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK ((frequency = 'WEEKLY') = (weekday IS NOT NULL)),
  CHECK ((frequency = 'MONTHLY') = (day_of_month IS NOT NULL))
);

-- Where Stripe pays the shop: a name and four digits to show, whether it
-- takes instant payouts, and since when it has been this account. The
-- number itself stays at Stripe.
CREATE TABLE IF NOT EXISTS onboarding.payout_accounts (
  merchant_id         UUID PRIMARY KEY REFERENCES onboarding.merchants (id),
  external_account_id STRING NOT NULL,
  kind                STRING NOT NULL CHECK (kind IN ('bank_account', 'card')),
  name                STRING NOT NULL,
  last4               STRING NOT NULL,
  instant             BOOL NOT NULL,
  fingerprint         STRING,
  since               TIMESTAMPTZ NOT NULL,
  -- NULL for the first account a shop ever gave.
  changed_at          TIMESTAMPTZ,
  updated_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);
