-- What each ledger account holds, however that is stored.
--
-- Reconciliation compares this with the postings. It used to read the balance
-- tables itself, so when 0160 split busy balances over several rows, a
-- reconciliation process still running the old code saw missing money and
-- raised false alarms until it was restarted with core. Now a migration that
-- changes how balances are stored replaces this view in the same file, and the
-- running reconciliation is right from that moment.
--
-- For whole-ledger checks only. Core reads single accounts by primary key
-- (Ledger.balances): this view adds up both tables first.
USE jwallet;

CREATE VIEW IF NOT EXISTS ledger.account_totals AS
  SELECT ledger_account_id, sum(amount)::INT8 AS amount
    FROM (SELECT ledger_account_id, amount FROM ledger.balances
          UNION ALL SELECT ledger_account_id, amount FROM ledger.balance_shards) AS parts
   GROUP BY ledger_account_id;

GRANT SELECT ON ledger.account_totals TO python_recon;
