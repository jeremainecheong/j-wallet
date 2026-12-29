-- The due index is used as a queue: every delivery enters it, moves (a claim
-- pushes next_attempt_at forward) and leaves within a second or so. CockroachDB
-- keeps the old index entries for the default gc.ttl (4 hours), and a worker
-- looking for due deliveries reads through all of them, so claims get slower
-- the more was delivered that day. Ten minutes is far longer than any query
-- that needs an old version of this index.
USE jwallet;

ALTER INDEX integration.merchant_webhook_deliveries@merchant_webhook_deliveries_due
  CONFIGURE ZONE USING gc.ttlseconds = 600;
