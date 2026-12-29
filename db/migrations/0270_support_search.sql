-- Support finds a customer by email, name, shop or order, and sees everything
-- about them in one timeline (ruby/core/packs/support, ruby/gems/jwallet-ops).
USE jwallet;

-- Names are encrypted, so each row also keeps one keyed hash per word of the
-- name (Jwallet::Shared::NameIndex). NULL until ruby/core/bin/encrypt-fields
-- has filled in rows from before this column.
ALTER TABLE identity.buyer_profiles ADD COLUMN IF NOT EXISTS name_tokens STRING[];
ALTER TABLE onboarding.people ADD COLUMN IF NOT EXISTS name_tokens STRING[];
CREATE INVERTED INDEX IF NOT EXISTS buyer_profiles_by_name ON identity.buyer_profiles (name_tokens);
CREATE INVERTED INDEX IF NOT EXISTS people_by_name ON onboarding.people (name_tokens);

-- Shops by any part of what they are called, and by the people behind them.
CREATE INVERTED INDEX IF NOT EXISTS merchants_by_name_part ON onboarding.merchants (name gin_trgm_ops);
CREATE INDEX IF NOT EXISTS people_by_email ON onboarding.people (email);
CREATE INDEX IF NOT EXISTS legal_entities_by_support_email ON onboarding.legal_entities (support_email);

-- An order by the shop's own number for it, and a payment by Stripe's charge.
CREATE INDEX IF NOT EXISTS orders_by_reference ON orders.orders (lower(merchant_reference), created_at DESC)
  WHERE merchant_reference != '';
CREATE INDEX IF NOT EXISTS payments_by_stripe_charge ON payments.payments (stripe_charge_id) WHERE stripe_charge_id IS NOT NULL;

-- A shop's refunds, newest first, without reading all of its orders.
ALTER TABLE payments.refunds ADD COLUMN IF NOT EXISTS merchant_id UUID;
UPDATE payments.refunds AS r SET merchant_id = o.merchant_id
  FROM orders.orders AS o WHERE o.id = r.order_id AND r.merchant_id IS NULL;
CREATE INDEX IF NOT EXISTS refunds_by_merchant ON payments.refunds (merchant_id, created_at DESC, id DESC);

-- What staff wrote for each other when they stopped something. The customer
-- may be shown the reason, never the note.
ALTER TABLE identity.buyer_restrictions ADD COLUMN IF NOT EXISTS note STRING NOT NULL DEFAULT '';
ALTER TABLE onboarding.restrictions ADD COLUMN IF NOT EXISTS note STRING NOT NULL DEFAULT '';
CREATE INDEX IF NOT EXISTS buyer_restrictions_history ON identity.buyer_restrictions (buyer_id, created_at DESC);
CREATE INDEX IF NOT EXISTS restrictions_history ON onboarding.restrictions (merchant_id, created_at DESC);

-- The console reads the history of stops, and who made them by name. The view
-- shows only the name: ops.operators holds credentials, and its rows stay closed.
GRANT SELECT ON onboarding.restrictions TO ops_reader;
GRANT USAGE ON SCHEMA ops TO ops_reader;
CREATE VIEW IF NOT EXISTS audit.staff_names AS SELECT id, name FROM ops.operators;
GRANT SELECT ON audit.staff_names TO ops_reader;

-- Someone who paid by card without an account is known only by the address
-- they gave for the receipt.
CREATE INDEX IF NOT EXISTS payment_attempts_by_receipt_email ON payments.payment_attempts (lower(receipt_email), created_at DESC)
  WHERE receipt_email IS NOT NULL;
