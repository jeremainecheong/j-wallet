# webhook_dispatcher

Karafka consumer, added in phase 2. Reads outbox topics from Kafka and delivers signed webhooks to
merchants, with retries and a delivery record per attempt. Merchants deduplicate on `event_id`.
