# Webhooks and emails

Both start the same way: core writes an event in the same transaction as the money, a changefeed carries it to Kafka, and a
consumer turns it into webhooks or emails. In all cases below, messages are delayed, not lost.

## ChangefeedBehind

**Means.** Events are not leaving the database.

**Confirm.** `SELECT job_id, status, running_status, error FROM [SHOW CHANGEFEED JOBS];` Three must be `running`.

**Do.** Kafka down: restore it and the feeds resume. A feed `paused`: `RESUME JOB <id>`. A feed `failed`: fix the error, then
`make changefeeds` (Kubernetes: `deploy/k8s/scripts/migrate.sh`), which creates them when none is running. If one still runs,
`CANCEL JOB` it first. A new feed sends every event again; consumers ignore the ones they have seen.

## ConsumerBehind

**Means.** Events reach Kafka faster than `webhook-dispatcher` or `mail-consumer` handles them.

**Do.** Not falling: read the consumer's logs, and look for one event that fails repeatedly. Falling: wait, it is catching up.
Recurring under load: add replicas, up to the topic's number of partitions (12 on Kubernetes, where `deploy/k8s/scripts/topics.sh`
sets it). With `components/autoscale` Kubernetes adds them itself, so this alert means that four were not enough.

## WebhookBacklog

**Means.** Webhooks are due and we are not sending them. A merchant's broken server does not cause this alert, since its retries are not yet due.

**Do.** Check `webhook-delivery` is up. Many endpoints timing out at once can fill all its threads: `SELECT endpoint_id, count(*) FROM integration.merchant_webhook_deliveries WHERE status = 'PENDING' GROUP BY 1 ORDER BY 2 DESC LIMIT 5;`
Raise the replicas (with `components/autoscale`, `maxReplicaCount` in `workers.yaml`), or disable the worst endpoint and tell the merchant: `bin/webhooks disable ENDPOINT_ID`.

## WorkersNotFollowing

**Means.** With `components/autoscale`, KEDA is down, cannot read a queue, or was paused. The number of workers stays as it was,
so nothing is lost, and a burst is processed more slowly.

**Confirm.** `kubectl -n jwallet get scaledobject,hpa`, then `kubectl -n keda logs deploy/keda-operator | grep ERROR`.

**Do.** Kafka or the database down: restore it. KEDA down: `kubectl -n keda get pods`. `PAUSED` is `True`: somebody set the
annotation `autoscaling.keda.sh/paused`; remove it when they are done. In the meantime set the number manually:
`kubectl -n jwallet scale deploy/webhook-delivery --replicas=4`.

## EmailBacklog

**Means.** Emails are delayed by over five minutes, including sign-in codes, so buyers cannot sign in.

**Do.** Read the `mail-sender` logs. Refused by the provider: check `RESEND_API_KEY` or `SMTP_URL` and the account's limits. The sender keeps
trying and drops codes that have expired.

## EventsHeld

**Means.** Core wrote an event that does not fit its schema in `ruby/gems/jwallet-shared/events`, usually because a release added
or changed a field and not the file. The payment itself is correct. No webhook and no email was sent.

**Do.** In the core container, `bin/held-events` lists each one and what is wrong with it.
- The event is correct and the schema is outdated: correct the file, release, then `bin/held-events release`. Buyers get no email
  about anything over a day old.
- The event is wrong: fix the code first. Then correct the waiting events' `payload` in `integration.outbox` by hand, and release them.

Released events keep their id and time, but arrive after later events about the same order.
