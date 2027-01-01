-- How many webhooks are due and not being sent, for the autoscaler that adds webhook senders
-- (deploy/k8s/components/autoscale). One shop counts for 500 at most: a server that hangs lets
-- its webhooks pile up, and more senders would not help it. Read every 15 seconds, so it looks at
-- the 20,000 that are due longest, straight from the index the senders use, and no further.
USE jwallet;

CREATE VIEW IF NOT EXISTS monitoring.webhooks_waiting AS
  SELECT COALESCE(sum(LEAST(due, 500)), 0)::INT8 AS waiting
    FROM (SELECT count(*) AS due
            FROM (SELECT endpoint_id FROM integration.merchant_webhook_deliveries
                   WHERE status = 'PENDING' AND next_attempt_at <= now()
                   ORDER BY next_attempt_at LIMIT 20000) AS longest
           GROUP BY endpoint_id) AS by_endpoint;
GRANT SELECT ON monitoring.webhooks_waiting TO monitor;
