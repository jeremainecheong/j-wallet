# Fraud checks

Core scores every payment, top-up, transfer and payout before money moves. From 60 points a manual review is required; from 90 a
payment is refused. [ADR 0016](../architecture/0016-fraud-checks.md) has the reasons, and the ops console has the queue:
**Fraud**.

## Decide a review

Open **Fraud**, oldest first: a shop or a customer is waiting for their money. The page shows why the check stopped the
transaction, which data was available, and the customer's history.

- **Approve.** A payment's money goes to the shop. A transfer, top-up or payout has not happened yet: the customer gets an email
  and can retry for 72 hours.
- **Reject as fraud.** A payment is refunded in full. Other transactions are not executed, and the same request is refused for 30
  days.

Block the browser or the card only when you are sure. Block the customer only if the account itself belongs to the fraudster: a
customer whose account was taken over is the victim. A decision cannot be reversed in the console. The reviewer and the note are
in the audit log.

## FraudReviewsWaiting

**Means.** A review has been open for more than four hours. Nothing is broken; the queue needs staff.

**Do.** Decide the open reviews. If the queue is long, check the reasons: the same one on all of them means one attacker, or one
faulty rule (see FraudStoppingMany).

## FraudChecksGuessing

**Means.** Core could not read the required data in time (150 ms a query) and decides by amount only. Small payments go through.
Larger payments are accepted but held, and larger transfers and every payout wait.

**Confirm.** Core's logs for `risk.check_failed`, which has the error. The database's latency in **Infrastructure**.

**Do.** Treat it as a slow database ([platform](platform.md)). It recovers automatically within five seconds after the database
does. Afterwards process the reviews it created: their reason says that the check was unavailable. If only the fraud queries fail,
restart core with `RISK_MODE=observe` to let everything through. Nothing is blocked until you set it back.

## FraudChecksNotKept

**Means.** Check results are written after the payment, and some could not be saved. The ledger is correct. Later scores have
slightly less data, and the counts on the shop's page are slightly too low.

**Do.** The same as for a slow database. No repair is needed.

## FraudStoppingMany

**Means.** Within an hour more than 20 checks, and more than one in twenty, blocked or held a transaction.

**Confirm.** `SELECT r->>'text' AS reason, count(*) FROM risk.assessments, jsonb_array_elements(reasons) AS r WHERE action != 'ALLOW' AND created_at > now() - INTERVAL '1 hour' GROUP BY 1 ORDER BY 2 DESC LIMIT 10;`

**Do.** One shop and many declined cards: card testing at that shop, and the checks are working as intended. Inform the shop. A
staff-written rule at the top: remove it in **Rules**; it stops applying within seconds. A built-in rule at the top that blocks
honest customers: set `RISK_MODE=observe`, then change the rule and run `ruby/core/bin/risk-replay` before the release.

## FraudWatchStopped

**Means.** Flink ([python/fraud_watch](../../python/fraud_watch/README.md)) has not completed a checkpoint for five minutes: it is
down, cannot reach Kafka or cannot write its checkpoints. Core still checks every payment itself, and existing findings apply
until they expire. Only patterns across many payments are not detected.

**Confirm.** Flink's dashboard on port 8082 (`127.0.0.1` only) shows the failure. Or the logs:
`docker compose logs fraud-watch fraud-watch-worker`, in Kubernetes `kubectl -n jwallet logs deploy/fraud-watch --all-containers`.

**Do.** It restarts automatically without a retry limit and resumes from its last checkpoint. Kafka down: restore that first. If
it cannot read its checkpoint, start it once with `FRAUD_WATCH_START=fresh`: it reads the topic from the beginning and produces
the same findings again, so nothing is lost or counted twice. Remove the setting afterwards.

## FraudFindingsNotRead

**Means.** Flink runs, but `core-fraud-findings`, which writes its findings to core's database, does not.

**Do.** Read its logs and restart it. The findings wait in Kafka, and it resumes where it stopped. Findings that have expired in
the meantime no longer apply.

## FraudWatchUnreadable

**Means.** A message from the `risk.assessments` changefeed did not have the format Flink expects, and it was skipped. Most likely
a column changed.

**Confirm.** The worker's log: `skipped a message that is not a check`, with the reason but never the message.

**Do.** Compare `db/changefeeds/risk-checks.sql` with `python/fraud_watch/src/fraud_watch/checks.py`. After the fix, start Flink
once with `FRAUD_WATCH_START=fresh` to process the skipped messages again.
