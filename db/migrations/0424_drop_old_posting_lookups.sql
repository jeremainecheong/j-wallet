-- postings_of_account and postings_of_journal (0421) took over, and every
-- payment writes each index on this table at least four times.
USE jwallet;

-- safe: no query names it since the version that came with 0421, which has to be live first
DROP INDEX IF EXISTS ledger.postings@postings_by_account;
-- safe: the same
DROP INDEX IF EXISTS ledger.postings@postings_by_journal;
