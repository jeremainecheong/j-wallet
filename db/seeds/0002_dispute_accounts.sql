-- Money Stripe has withdrawn for open disputes and not yet returned or
-- recovered from the merchant. Each dispute nets to zero here once it closes.
USE jwallet;

-- owner_id is NULL, which a unique index never treats as a duplicate, so
-- guard the insert explicitly to keep this file safe to run twice.
INSERT INTO ledger.ledger_accounts (owner_type, owner_id, purpose, currency, non_negative)
SELECT 'platform', NULL, 'disputes_outstanding', 'USD', false
WHERE NOT EXISTS (
  SELECT 1 FROM ledger.ledger_accounts
  WHERE owner_type = 'platform' AND owner_id IS NULL AND purpose = 'disputes_outstanding' AND currency = 'USD'
);

INSERT INTO ledger.balances (ledger_account_id)
SELECT id FROM ledger.ledger_accounts WHERE owner_type = 'platform'
ON CONFLICT DO NOTHING;
