-- Who started an order's card payment, so a buyer's activity can list card
-- purchases next to wallet movements. Null for attempts made with a merchant
-- API key (no buyer) and for card-only attempts from before this column.
USE jwallet;

ALTER TABLE payments.payment_attempts ADD COLUMN IF NOT EXISTS buyer_id UUID;

CREATE INDEX IF NOT EXISTS attempts_by_buyer
  ON payments.payment_attempts (buyer_id, created_at DESC)
  WHERE buyer_id IS NOT NULL;

-- Split payments already know their buyer through the funding plan.
UPDATE payments.payment_attempts AS a
SET buyer_id = fp.buyer_id
FROM orders.funding_plans AS fp
WHERE fp.id = a.funding_plan_id AND a.buyer_id IS NULL;
