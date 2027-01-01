-- Every fraud check of a card payment or a transfer, for the patterns that go
-- across them (python/fraud_watch). Straight from the table, so that no payment
-- has an event more to write, and a check comes again when it gets its outcome.
-- Other operations are left out: no pattern reads them, and balance payments
-- are most of all there are. The reasons and the score stay here.
CREATE CHANGEFEED INTO 'kafka://kafka:19092?topic_name=jwallet.risk-checks.v1'
  WITH format = json
  AS SELECT 'risk.assessed' AS event_type, 1 AS schema_version, id, operation, action, enforced, outcome, amount, currency,
            buyer_id, merchant_id, counterparty_id, address_key, sale_id, signals, created_at
     FROM jwallet.risk.assessments WHERE operation IN ('card_payment', 'transfer');
