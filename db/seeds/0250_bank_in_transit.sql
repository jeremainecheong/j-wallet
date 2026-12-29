-- What wallets were given ahead of bank top-ups still on their way.
USE jwallet;

-- owner_id is NULL, which a unique index never treats as a duplicate, so
-- guard the insert explicitly to keep this file safe to run twice.
INSERT INTO ledger.ledger_accounts (owner_type, owner_id, purpose, currency, non_negative)
SELECT 'platform', NULL, 'bank_in_transit', 'USD', false
WHERE NOT EXISTS (
  SELECT 1 FROM ledger.ledger_accounts
  WHERE owner_type = 'platform' AND owner_id IS NULL AND purpose = 'bank_in_transit' AND currency = 'USD'
);

INSERT INTO ledger.balances (ledger_account_id)
SELECT id FROM ledger.ledger_accounts WHERE owner_type = 'platform'
ON CONFLICT DO NOTHING;
