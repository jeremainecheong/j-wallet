-- The ledger engine runs beside the ledger and is held against it (docs/architecture/0029). It hears of new journals from
-- the database's own log of commits, so payments do nothing for it. Python still cannot write to the ledger.
USE jwallet;

GRANT CHANGEFEED ON TABLE ledger.journals, ledger.postings TO python_recon;
