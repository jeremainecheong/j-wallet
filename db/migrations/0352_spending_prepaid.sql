-- Spending prepaid money: what the buyer sees of it afterwards, and the till.
USE jwallet;

-- A buyer's purchases paid with prepaid money, for their activity.
CREATE INDEX IF NOT EXISTS payments_prepaid_by_buyer ON payments.payments (buyer_id, created_at DESC)
  STORING (order_id, amount, currency) WHERE method = 'PREPAID' AND buyer_id IS NOT NULL;

ALTER TABLE orders.till_closings ADD COLUMN IF NOT EXISTS from_prepaid INT8 NOT NULL DEFAULT 0;
