-- Trace context (W3C traceparent) carried next to asynchronous work, so one
-- trace follows a payment from the API through Kafka to the merchant's
-- webhook. Nullable and without a default: no backfill, and services that run
-- without tracing leave it empty. Merchants never see it.
USE jwallet;

ALTER TABLE integration.outbox ADD COLUMN IF NOT EXISTS traceparent STRING;
ALTER TABLE integration.merchant_webhook_deliveries ADD COLUMN IF NOT EXISTS traceparent STRING;
