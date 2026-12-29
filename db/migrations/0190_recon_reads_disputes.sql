-- Reconciliation matches card disputes too: the money Stripe withdraws when a
-- dispute opens and returns when it is won. Read only, like its other sources.
USE jwallet;

GRANT USAGE ON SCHEMA cases TO python_recon;
GRANT SELECT ON TABLE cases.disputes, cases.dispute_movements TO python_recon;
