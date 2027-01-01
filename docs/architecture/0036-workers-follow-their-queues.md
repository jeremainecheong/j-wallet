# 0036. Workers follow their queues

Status: accepted (2027-01-01). For Kubernetes; Docker Compose, and the live demo that runs on it, keep one worker of each kind.

## Context

After somebody pays, workers do the rest: one reads the event and writes down which shops to tell, one tells the shops' servers, one turns
events into emails. There was one of each. On a quiet day that is right. In a rush what waits grows, and a shop hears of a sale a minute
later than it could. Always running six of each would pay for a rush all day long.

Kubernetes adds copies by itself when a processor is busy. That works for the website, and not for these: a worker that waits for a
shop's server to answer uses almost no processor while thousands of webhooks wait behind it. What matters is how much waits.

## Decision

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/workers-dark.svg"><img src="../images/workers-light.svg" width="100%" alt="Workers follow their queues. Payments become events in Kafka. One kind of worker notes which shops to tell, another sends the webhooks, a third turns events into emails. KEDA counts the events nobody has read in Kafka, and asks the money monitor how many webhooks are due, and tells Kubernetes how many workers that needs: from one to four or six. In a rush of 15,000 webhooks all were delivered after 82 seconds instead of 119, and none was lost."></picture>

**[KEDA](https://keda.sh) reads the queues and tells Kubernetes how many workers they need.** `components/autoscale` holds the rules:

| worker | what it counts | one worker for every | from | to |
|---|---|---|---|---|
| `webhook-dispatcher` | events in Kafka it has not read | 2,000 | 1 | 4 |
| `webhook-delivery` | webhooks that are due, in the database, counted by the monitor | 250 | 1 | 6 |
| `mail-consumer` | events in Kafka it has not read, both topics together | 1,000 | 1 | 4 |

**Up fast, down slowly.** Kubernetes looks every 15 seconds and may double the number each time. It takes one away every 30 seconds, and only
after the queue has been short for three minutes, so a lull in a rush changes nothing.

**One at least, not none.** KEDA can switch a worker off completely. Starting one takes several seconds, and the first shop of the morning would wait for it.

**If the queue cannot be read, nothing changes.** Not knowing is no reason to add workers, or to take them away.

**One shop counts for at most 500 waiting webhooks.** A shop whose server hangs piles up thousands. More workers would not make it answer, only
hold more connections to it. So one such shop can bring in one more worker and not all of them ([`0670`](../../db/migrations/0670_webhooks_waiting.sql)).

**KEDA may do little.** It looks after our namespace only, may read none of our Secrets, and has no way into the database: the money monitor
counts the webhooks for it every five seconds. With the mesh it has an identity like everybody else, and is on the list for Kafka and the monitor only.

## What had to change first

Adding workers did nothing at first. Six senders were no faster than two, because each of these was in the way:

- **Kafka gave each topic one part, and a part has one reader.** The other readers would have had nothing to do. `scripts/topics.sh` splits the payment and
  ledger topics into 12. Events of one order can then be read out of order across the moment of the change. That is safe: a webhook is written down
  once whatever came before, and the mailer reads what it writes about from the database.
- **Every look at the queue walked over what had already left it.** CockroachDB keeps finished entries for ten minutes. After a rush of
  20,000 webhooks each look took 12 ms and found nothing. A sender now begins where it last found something, and looks from the front every 2 seconds.
- **A sender asked for work each time one of its 32 threads was free.** Half of its statements were questions. While much waits it now
  asks for eight at a time. This and the change above took one sender from about 95 webhooks a second to 135.
- **The database ran out of memory for queries.** Statements with a different number in them were each remembered as new: 245 MB over 91
  connections. Core and the workers now remember eight that differ only in that way. After the same rush it is 27 MB.

## Checked

`make queue-drill` on a real single-machine k3s cluster with KEDA; what it found is in the [scorecard](../scorecard.md#workers-that-follow-their-queues).

## Not chosen

- **Kubernetes' own autoscaler with numbers from Prometheus.** Needs an adapter as well, and then stops when Prometheus does. KEDA asks Kafka itself, and the monitor, which asks the database.
- **Lambda or another service of a cloud.** Costs money, and ties us to one.
- **Scaling the others too.** `mail-sender` and `stripe-bridge-worker` wait for limits that Resend and Stripe set for our account, so more of them get no more done.
  The sweepers and `recon` have a fixed job at a fixed time. Core, edge_api and web are busy with the processor, which `components/copies` follows.

## Consequences

- A cluster needs KEDA once (`scripts/install-keda.sh`): three small pods, 75 millicores and 300 MB requested, Apache 2.0, no cost. `up.sh` and `release.sh` stop at once when it is missing.
- Without KEDA running, everything goes on with the workers there are. The alert `WorkersNotFollowing` says so
  ([runbook](../runbooks/webhooks-and-emails.md#workersnotfollowing)).
- What a sixth sender adds is limited by the database, as everything here is. More than the maxima above needs more machines, not more workers.
- A topic's parts can be added to and never taken away. 12 divides evenly among 1, 2, 3, 4 and 6 readers.
