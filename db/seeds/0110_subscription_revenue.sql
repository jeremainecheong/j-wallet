-- What merchants pay for their J-Wallet plan, kept apart from payment fees.
USE jwallet;

-- owner_id is NULL, which a unique index never treats as a duplicate, so
-- guard the insert explicitly to keep this file safe to run twice.
INSERT INTO ledger.ledger_accounts (owner_type, owner_id, purpose, currency, non_negative)
SELECT 'platform', NULL, 'subscription_revenue', 'USD', false
WHERE NOT EXISTS (
  SELECT 1 FROM ledger.ledger_accounts
  WHERE owner_type = 'platform' AND owner_id IS NULL AND purpose = 'subscription_revenue' AND currency = 'USD'
);

INSERT INTO ledger.balances (ledger_account_id)
SELECT id FROM ledger.ledger_accounts WHERE owner_type = 'platform'
ON CONFLICT DO NOTHING;
