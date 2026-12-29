-- A shop's guests share its Wi-Fi. So that one person's declined cards do not
-- stop the whole queue, checks tell browsers on a network apart, and know a
-- payment for a sale rung up at the till (orders.till_sales).
USE jwallet;

ALTER TABLE risk.assessments ADD COLUMN IF NOT EXISTS sale_id UUID;

-- Each holds all that a check reads, so two are replaced by wider ones.
CREATE INDEX IF NOT EXISTS assessments_by_network ON risk.assessments (address_key, created_at DESC)
  STORING (operation, action, enforced, outcome, amount, buyer_id, counterparty_id, card_key, device_key)
  WHERE address_key IS NOT NULL;
CREATE INDEX IF NOT EXISTS assessments_by_shop ON risk.assessments (merchant_id, created_at DESC)
  STORING (operation, action, enforced, outcome, amount, buyer_id, counterparty_id, card_key, sale_id)
  WHERE merchant_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS assessments_by_sale ON risk.assessments (sale_id, created_at DESC)
  STORING (operation, action, enforced, outcome, amount, buyer_id, counterparty_id, card_key)
  WHERE sale_id IS NOT NULL;

-- safe: no query names this index
DROP INDEX IF EXISTS risk.assessments@assessments_by_address;
-- safe: no query names this index
DROP INDEX IF EXISTS risk.assessments@assessments_by_merchant;
