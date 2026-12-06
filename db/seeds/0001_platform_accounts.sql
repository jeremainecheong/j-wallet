-- Platform ledger accounts that every flow posts against (USD only for now).
USE jwallet;

INSERT INTO ledger.ledger_accounts (owner_type, owner_id, purpose, currency, non_negative) VALUES
  ('platform', NULL, 'stripe_pending',     'USD', false),
  ('platform', NULL, 'stripe_available',   'USD', false),
  ('platform', NULL, 'fee_revenue',        'USD', false),
  ('platform', NULL, 'stripe_fees',        'USD', false),
  ('platform', NULL, 'refund_in_transit',  'USD', false),
  ('platform', NULL, 'dispute_losses',     'USD', false),
  ('platform', NULL, 'test_funding',       'USD', false)
ON CONFLICT DO NOTHING;

INSERT INTO ledger.balances (ledger_account_id)
SELECT id FROM ledger.ledger_accounts WHERE owner_type = 'platform'
ON CONFLICT DO NOTHING;
