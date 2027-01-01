# <picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/icons/webhook-dark.svg"><img src="../../docs/images/icons/webhook-light.svg" width="26" alt=""></picture> webhook_dispatcher

Delivers outbox events to merchants as signed webhooks. Plain Ruby with Sequel and Karafka.

<picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/events-dark.svg"><img src="../../docs/images/events-light.svg" width="100%" alt="Core writes the business change and an outbox row in one transaction. Two CockroachDB changefeeds publish the rows to two Kafka topics, keyed so that one entity&#x27;s events stay in order. webhook_dispatcher writes one delivery for each endpoint, claims it with a 60 second lease and sends it signed, with up to 20 tries over about three days. mailer writes one row for each message and sends it through Resend, SMTP or Web Push."></picture>

| Step | Process | Table |
| --- | --- | --- |
| Turn an event into one row per endpoint | `karafka server` (`OutboxConsumer`, `Fanout`) | `integration.merchant_webhook_deliveries` |
| Send what is due, and record each request | `bin/deliver` (`DeliveryWorker`) | `integration.merchant_webhook_attempts` |

A delivery is a separate fact from the business event. The event is final when core's transaction
commits; its deliveries can fail, repeat or be resent without changing it.

## Event contract for producers

A merchant receives an outbox event when:

- it is on a consumed topic (`WEBHOOK_TOPICS`, default `jwallet.payments.v1`), and
- its payload has a top-level `"merchant_id"` (UUID string). Events without one are skipped.

Use a dotted `event_type` (`payment.succeeded`, `order.completed`, `refund.succeeded`) and set
`partition_key` to the main resource id, so one resource's events stay in order on one partition.

## What the merchant receives

```
POST <endpoint url>
Content-Type: application/json
JWallet-Signature: t=1733475600,v1=<hex HMAC-SHA256 of "1733475600.<body>" with the endpoint secret>
JWallet-Event-Id: <event id>
JWallet-Event-Type: payment.succeeded
JWallet-Delivery-Attempt: 1

{"id":"<event id>","object":"event","type":"payment.succeeded","schema_version":1,
 "livemode":false,"created":1733475600,"data":{ ...the outbox payload... }}
```

- Any 2xx is success. Anything else (including 3xx: redirects are not followed), a timeout or a
  connection error is a failed attempt.
- Merchants verify with `Jwallet::WebhookDispatcher::Signature.verify!` (or the same few lines in any
  language) and reject timestamps older than 5 minutes.
- Delivery is at least once. Merchants deduplicate on the event `id`, and protect the business effect
  (shipping an order) by the resource id, because the same fact can also arrive through an API
  response.

## Retries, leases and resend

- Failed attempts retry with exponential backoff: 1 minute doubling to a 6 hour cap, jittered to
  50-100% of the delay, 20 attempts (about 3 days). Then the delivery is `FAILED`.
- One loop claims due deliveries for `WEBHOOK_CONCURRENCY` sending threads, never more than are free,
  so a claimed delivery does not wait behind a slow one. An endpoint that already holds half of the
  threads is passed over until some finish, so one hanging server cannot delay other merchants.
- A claim is one statement: `FOR UPDATE SKIP LOCKED`, increment the attempt number, and push
  `next_attempt_at` forward by a lease (60 s), committed before sending. If it dies, another worker
  sends again after the lease. The attempt number is a fencing token: a late worker cannot overwrite
  a newer attempt's outcome.
- Resend (`Resend.call` or `bin/webhooks resend`) works on any delivery, including succeeded and
  failed ones, and on an endpoint created after the event (the body is rebuilt from the outbox row).
  It is recorded as a `RESEND` attempt.
- `Resend.all_failed` queues everything an endpoint missed, up to 1,000 at a time and never test events.
- A test event (`TestEvent`) is created on request and uses the same delivery path as a real one, so it tests the address, the
  signature and the response. It has no outbox row, its body contains `"test_event": true`, and it is sent once.
- Disabling an endpoint cancels its pending deliveries.

## Safety

- Endpoint URLs must be `https` and must resolve to public addresses: loopback, private, link-local
  (cloud metadata) and similar ranges are refused, and the request goes to the address that was
  checked. `WEBHOOK_ALLOW_HTTP=1` and `WEBHOOK_ALLOW_PRIVATE_HOSTS=1` relax this for local work only.
- The dispatcher connects as its own `webhook_dispatcher` role, which can read the outbox and write
  only the three webhook tables.
- One delivery takes at most 20 seconds and reads at most the first kilobyte of the answer.
- Signing secrets are encrypted in the endpoints table with `WEBHOOK_SECRET_KEYS`, which only core and
  `bin/deliver` hold. `ruby/core/bin/encrypt-fields` moves them to a new key.

## Running

```sh
make up migrate changefeeds                # from the repo root
export DATABASE_URL=postgresql://webhook_dispatcher@localhost:26257/jwallet?sslmode=disable
export $(grep ^WEBHOOK_SECRET_KEYS ../../.env.example)
export WEBHOOK_ALLOW_HTTP=1 WEBHOOK_ALLOW_PRIVATE_HOSTS=1   # to deliver to a local test server
bundle install
bin/webhooks add <merchant_id> http://localhost:4242/hooks   # prints the secret once
bundle exec karafka server                 # outbox -> deliveries
bin/deliver                                # deliveries -> merchants
bin/webhooks stats                         # counts by status, oldest pending age
```

Specs: `ADMIN_DATABASE_URL=postgresql://root@localhost:26257/jwallet?sslmode=disable bundle exec rspec`
(database specs are skipped unless both URLs are set; CI sets them).

| Setting | Default |
| --- | --- |
| `KAFKA_BROKERS` | `localhost:9092` |
| `WEBHOOK_TOPICS` | `jwallet.payments.v1` (comma separated) |
| `WEBHOOK_MAX_ATTEMPTS` | `20` |
| `WEBHOOK_RETRY_BASE_SECONDS` / `WEBHOOK_RETRY_MAX_SECONDS` | `60` / `21600` |
| `WEBHOOK_LEASE_SECONDS` | `60` |
| `WEBHOOK_CONCURRENCY` / `WEBHOOK_BATCH_SIZE` / `WEBHOOK_POLL_SECONDS` | `32` / `8` / `0.1` |

Merchants manage endpoints through edge_api (`/v1/webhook_endpoints`), which calls core's
`WebhookEndpointsService`; core uses this library as a gem. Not built yet:
Compose/Kubernetes service definitions.
