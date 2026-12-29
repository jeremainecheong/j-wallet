-- Webhook tools in the dashboard: test events, one delivery in full, and
-- sending every failed one again.
USE jwallet;

-- Copied from the merchant, whose mode never changes, so the dispatcher can
-- say on each event whether the money was real without reading merchants.
ALTER TABLE integration.merchant_webhook_endpoints ADD COLUMN IF NOT EXISTS livemode BOOL NOT NULL DEFAULT false;
UPDATE integration.merchant_webhook_endpoints SET livemode = true
 WHERE merchant_id IN (SELECT id FROM onboarding.merchants WHERE mode = 'LIVE') AND NOT livemode;

-- An invented event the merchant asked for. It is tried once: someone is
-- waiting for the answer, and nothing is lost if it does not arrive.
ALTER TABLE integration.merchant_webhook_deliveries ADD COLUMN IF NOT EXISTS test BOOL NOT NULL DEFAULT false;

-- One endpoint's failed deliveries, newest first, however many succeeded.
CREATE INDEX IF NOT EXISTS merchant_webhook_deliveries_by_endpoint_status
  ON integration.merchant_webhook_deliveries (endpoint_id, status, created_at DESC);
