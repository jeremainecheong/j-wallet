-- The same two ways to find postings, now with the amounts in the index. Adding up an account
-- or a journal had to look up every posting separately, or read the whole table: with 4 million
-- postings the nightly check of the books took 44 seconds, and now takes 8.
--
-- The old one goes last, so there is always one to read from. The version before this one names
-- postings_by_journal in a query, so that one stays until this version is live everywhere.
USE jwallet;

CREATE INDEX IF NOT EXISTS postings_of_account ON ledger.postings (ledger_account_id, created_at)
  STORING (journal_id, amount, currency);
CREATE INDEX IF NOT EXISTS postings_of_journal ON ledger.postings (journal_id)
  STORING (ledger_account_id, amount, currency);
-- safe: no query names this index
DROP INDEX IF EXISTS ledger.postings@postings_by_account;
