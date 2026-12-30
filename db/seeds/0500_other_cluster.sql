-- What this cluster holds for, or is owed by, the other one. A copied journal
-- keeps the shop's own postings and puts everybody else's here.
USE jwallet;

INSERT INTO ledger.ledger_accounts (owner_type, owner_id, purpose, currency, non_negative)
SELECT 'platform', NULL, 'other_cluster', 'USD', false
WHERE NOT EXISTS (
  SELECT 1 FROM ledger.ledger_accounts
  WHERE owner_type = 'platform' AND owner_id IS NULL AND purpose = 'other_cluster' AND currency = 'USD'
);

INSERT INTO ledger.balances (ledger_account_id)
SELECT id FROM ledger.ledger_accounts WHERE owner_type = 'platform'
ON CONFLICT DO NOTHING;
