-- Money J-Wallet has transferred to merchants' Stripe connected accounts and
-- not yet seen paid out to their banks (an asset, like stripe_available).
USE jwallet;

INSERT INTO ledger.ledger_accounts (owner_type, owner_id, purpose, currency, non_negative) VALUES
  ('platform', NULL, 'connect_balances', 'USD', false)
ON CONFLICT DO NOTHING;

INSERT INTO ledger.balances (ledger_account_id)
SELECT id FROM ledger.ledger_accounts WHERE owner_type = 'platform'
ON CONFLICT DO NOTHING;
