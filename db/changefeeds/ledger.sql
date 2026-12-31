CREATE CHANGEFEED INTO 'kafka://kafka:19092?topic_name=jwallet.ledger.v1'
  WITH key_column = 'partition_key', unordered, format = json
  AS SELECT event_id, event_type, schema_version, partition_key, payload, created_at, traceparent
     FROM jwallet.integration.outbox WHERE topic = 'jwallet.ledger.v1';
