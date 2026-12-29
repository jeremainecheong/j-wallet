# Fraud checks

Core scores every payment, top-up, transfer and payout before money moves. From 60 points somebody has to look; from 90 a payment is
refused. [ADR 0016](../architecture/0016-fraud-checks.md) has the reasons, and the ops console has the queue: **Fraud**.

## Decide a review

Open **Fraud**, oldest first: a shop is waiting for its money or a customer for theirs. The page says why the check stopped it, what
was known, and what the same customer did before.

- **It is fine.** A payment's money goes to the shop. A transfer, top-up or payout has not happened: the person gets an email and may do it again for 72 hours.
- **It is fraud.** A payment is refunded in full. Anything else stays undone, and the same thing is refused for 30 days.

Remember the browser or the card when you are sure. Remember the customer only when the account itself is a thief's: a customer whose account was
taken over is the victim. A decision cannot be taken back in the console. Who decided, and the note, are in the audit log.

## FraudReviewsWaiting

**Means.** Somebody has waited more than four hours for a decision. Nothing is broken; people are missing.

**Do.** Decide it. If the queue is long, look at the reasons: the same one on all of them is one thief, or one bad rule (see FraudStoppingMany).

## FraudChecksGuessing

**Means.** Core could not read the facts in time (150 ms a query) and decides by amount alone. Small payments go on. Larger payments are
taken and kept back, larger transfers and every payout wait.

**Confirm.** Core's logs for `risk.check_failed`, which has the error. The database's latency in **Infrastructure**.

**Do.** Treat it as a slow database ([platform](platform.md)). It recovers by itself within five seconds of the database. Afterwards
settle the reviews it left: their reason says the check was not available. If only the fraud queries fail, restart core with `RISK_MODE=observe` to let everything through,
and know that nothing is stopped until you set it back.

## FraudChecksNotKept

**Means.** What checks found is written after the payment, and some could not be. The money is right. Later scores know a little less, and the
shop's page counts a few too few.

**Do.** The same as for a slow database. Nothing has to be repaired.

## FraudStoppingMany

**Means.** Within an hour more than 20 checks, and more than one in twenty, stopped something or made it wait.

**Confirm.** `SELECT r->>'text' AS reason, count(*) FROM risk.assessments, jsonb_array_elements(reasons) AS r WHERE action != 'ALLOW' AND created_at > now() - INTERVAL '1 hour' GROUP BY 1 ORDER BY 2 DESC LIMIT 10;`

**Do.** One shop and many declined cards: somebody is trying out stolen cards there, and the checks are doing their work. Tell the shop.
A rule of our own at the top: remove it in **Rules and lists**; it stops counting within seconds. A built-in rule at the top with honest
customers behind it: `RISK_MODE=observe`, then change the rule and run `ruby/core/bin/risk-replay` before it goes out.
