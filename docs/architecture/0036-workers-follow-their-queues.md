# 0036. Queue-based autoscaling

Status: accepted (2027-01-01). For Kubernetes; Docker Compose, and the live demo that runs on it, keep one worker of each kind.

## Context

After a payment, background workers do the remaining work: one reads the event and records which webhooks to send, one sends the
webhooks, and one turns events into emails. There was one of each. That is enough at low load. During a burst the queues grow, and
a shop may be notified of a sale a minute late. Always running six of each would reserve peak capacity all day.

Kubernetes can scale on CPU usage. That works for the website but not for these workers: one that waits for a shop's server to
respond uses almost no CPU while thousands of webhooks are queued. The right metric is queue length.

## Decision

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/workers-dark.svg"><img src="../images/workers-light.svg" width="100%" alt="Queue-based autoscaling. Payments become events in Kafka. The webhook dispatcher records which shops to notify, the webhook delivery worker sends the webhooks, and the mail consumer turns events into emails. KEDA reads the consumer lag from Kafka and the number of due webhooks from the monitor, and scales each worker from one to four or six replicas. In a burst of 15,000 webhooks all were delivered after 82 seconds instead of 119, and none was lost."></picture>

**[KEDA](https://keda.sh) scales the workers by queue length.** `components/autoscale` holds the rules:

| worker | metric | target per worker | min | max |
|---|---|---|---|---|
| `webhook-dispatcher` | consumer lag in Kafka | 2,000 | 1 | 4 |
| `webhook-delivery` | due webhooks in the database, reported by the monitor | 250 | 1 | 6 |
| `mail-consumer` | consumer lag in Kafka, both topics combined | 1,000 | 1 | 4 |

**Scale up fast, scale down slowly.** Kubernetes evaluates every 15 seconds and may double the number of workers each time. It
removes one every 30 seconds, and only after the queue has been short for three minutes, so a brief pause in a burst has no
effect.

**At least one worker, no scale to zero.** KEDA can scale a worker to zero. But a cold start takes several seconds, which would
delay the first notification.

**If the queue cannot be read, the number of workers stays the same.** Missing data should neither add nor remove workers.

**One shop counts for at most 500 waiting webhooks.** A shop whose server hangs can accumulate thousands. More workers would not
help, they would only hold more connections to it. So one such shop can add at most one worker
([`0670`](../../db/migrations/0670_webhooks_waiting.sql)).

**KEDA has minimal permissions.** It manages only our namespace, cannot read our Secrets, and has no database access: the money
monitor counts the webhooks for it every five seconds. In the mesh it has its own identity, which is allowed to reach only Kafka
and the monitor.

## Bottlenecks removed first

At first, adding workers had no effect. Six senders were no faster than two, because of these bottlenecks:

- **Each Kafka topic had one partition, and a partition has one consumer per group.** Additional consumers would have been idle.
  `scripts/topics.sh` splits the payment and ledger topics into 12 partitions. During the change, events of one order can be read
  out of order. This is safe: a webhook is recorded once regardless of order, and the mailer reads the current data from the
  database.
- **Every queue query scanned deleted entries.** CockroachDB keeps them for ten minutes. After a burst of 20,000 webhooks each
  query took 12 ms and returned nothing. A sender now continues from its last position, and scans from the start every 2 seconds.
- **A sender queried for work whenever one of its 32 threads was free.** Half of its statements were such queries. When the queue
  is long it now fetches eight at a time. This and the change above raised one sender from about 95 webhooks a second to 135.
- **The database ran out of query memory.** Statements that differed only in a number were each prepared separately: 245 MB over
  91 connections. Core and the workers now keep at most eight such variants. After the same burst it is 27 MB.

## Verification

`make queue-drill` on a real single-machine k3s cluster with KEDA; the results are in the
[scorecard](../scorecard.md#autoscaling-workers).

## Not chosen

- **The Kubernetes autoscaler with Prometheus metrics.** It also needs an adapter, and would depend on Prometheus. KEDA queries
  Kafka directly, and the monitor, which queries the database.
- **Lambda or another cloud service.** It costs money and creates vendor lock-in.
- **Scaling the other workers too.** `mail-sender` and `stripe-bridge-worker` are limited by the rate limits that Resend and
  Stripe set for our account, so more replicas would not increase throughput. The sweepers and `recon` run fixed scheduled jobs.
  Core, edge_api and web are limited by CPU, which `components/copies` scales on.

## Consequences

- A cluster needs KEDA once (`scripts/install-keda.sh`): three small pods, 75 millicores and 300 MB requested, Apache 2.0, no
  cost. `up.sh` and `release.sh` fail immediately when it is missing.
- If KEDA is down, the current workers keep running. The alert `WorkersNotFollowing` reports it
  ([runbook](../runbooks/webhooks-and-emails.md#workersnotfollowing)).
- The gain from a sixth sender is limited by the database. Going beyond the maximums above requires more machines, not more
  workers.
- Partitions can be added to a topic but never removed. 12 divides evenly among 1, 2, 3, 4 and 6 consumers.
