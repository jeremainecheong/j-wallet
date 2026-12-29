-- One changefeed per Kafka topic, each a CDC query over integration.outbox.
-- key_column keeps every event for one entity on one partition (ADR 0002).
-- Requires kv.rangefeed.enabled.
SET CLUSTER SETTING kv.rangefeed.enabled = true;

CREATE CHANGEFEED INTO 'kafka://kafka:19092?topic_name=jwallet.payments.v1'
  WITH key_column = 'partition_key', unordered, format = json
  AS SELECT event_id, event_type, schema_version, partition_key, payload, created_at, traceparent
     FROM jwallet.integration.outbox WHERE topic = 'jwallet.payments.v1';

CREATE CHANGEFEED INTO 'kafka://kafka:19092?topic_name=jwallet.ledger.v1'
  WITH key_column = 'partition_key', unordered, format = json
  AS SELECT event_id, event_type, schema_version, partition_key, payload, created_at, traceparent
     FROM jwallet.integration.outbox WHERE topic = 'jwallet.ledger.v1';
