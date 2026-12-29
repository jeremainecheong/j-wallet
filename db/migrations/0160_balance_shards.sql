-- Hot accounts. Every wallet payment credits the platform's fee account and
-- its merchant's pending account. With one balance row per account, payments
-- that share nothing else queue on those rows for the length of a
-- transaction, so the whole platform pays at the speed of one row.
--
-- Accounts that may go negative (ledger_accounts.non_negative = false) need
-- no funds check, so nobody has to read their balance before posting to them.
-- Their changes are spread over a few rows here, and the balance is
-- balances.amount plus the sum of the shards. Accounts with a floor (wallets,
-- merchant available, held, reserve) keep their single row: the check that
-- they stay above zero needs one place to look.
--
-- Shards hold parts of one amount, not copies of it (guide chapter 05).
-- Existing balances stay where they are; nothing is moved.
USE jwallet;

-- No foreign key: a shard is only ever written in the statement that writes the
-- account's posting, whose own foreign key already checks the account.
CREATE TABLE IF NOT EXISTS ledger.balance_shards (
  ledger_account_id UUID NOT NULL,
  shard             INT2 NOT NULL CHECK (shard BETWEEN 0 AND 255),
  amount            INT8 NOT NULL DEFAULT 0,
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (ledger_account_id, shard)
);
