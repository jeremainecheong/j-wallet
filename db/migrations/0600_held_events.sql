-- Events that did not fit their schema wait in the outbox under "held:<topic>", which no
-- changefeed publishes (ADR 0026). There should be none; finding them must not read every event.
USE jwallet;

CREATE INDEX IF NOT EXISTS outbox_held ON integration.outbox (created_at) STORING (topic, partition_key, event_type)
  WHERE topic LIKE 'held:%';

CREATE VIEW IF NOT EXISTS monitoring.held_events AS
  SELECT topic, event_type, created_at FROM integration.outbox WHERE topic LIKE 'held:%';
GRANT SELECT ON monitoring.held_events TO monitor;
