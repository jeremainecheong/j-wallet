-- Ledger integrity also compares every shop's finished report days with the
-- ledger they were worked out from.
USE jwallet;

GRANT USAGE ON SCHEMA reports TO python_recon;
GRANT SELECT ON reports.shops, reports.accounts, reports.hours TO python_recon;
