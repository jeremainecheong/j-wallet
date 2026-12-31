# Runbooks

Every alert links to its entry here. An entry says what the alert means for customers and shops, how to confirm it, what to
do, and what never to do. A check fails if an alert has no entry (`observability/check.sh`).

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/watching-dark.svg"><img src="../images/watching-light.svg" width="100%" alt="Prometheus reads metrics from every service. Logs and OpenTelemetry traces go through Alloy, which hides personal data, to Loki and Tempo. Ruby services say 19 times a second which line they are running, and CockroachDB which statement; Pyroscope adds it up. The monitor, in Python, reads the books every few seconds and reports to Prometheus as well. Its 71 alert rules go to Alertmanager and on to Slack or Discord, and every alert links to a runbook. Grafana shows all of it: find a payment, money, services, infrastructure, fraud, releases and processor time."></picture>

| | Money | |
| --- | --- | --- |
| <picture><source media="(prefers-color-scheme: dark)" srcset="../images/icons/scale-dark.svg"><img src="../images/icons/scale-light.svg" width="20" alt=""></picture> | [ledger](ledger.md) | The books: balance, overdrafts, drift |
| <picture><source media="(prefers-color-scheme: dark)" srcset="../images/icons/search-dark.svg"><img src="../images/icons/search-light.svg" width="20" alt=""></picture> | [reconciliation](reconciliation.md) | Our records against Stripe's. [One exception, step by step](stripe-reconciliation-exception.md) |
| <picture><source media="(prefers-color-scheme: dark)" srcset="../images/icons/creditcard-dark.svg"><img src="../images/icons/creditcard-light.svg" width="20" alt=""></picture> | [card-payments](card-payments.md) | Payments that are unknown, stuck or declined |
| <picture><source media="(prefers-color-scheme: dark)" srcset="../images/icons/landmark-dark.svg"><img src="../images/icons/landmark-light.svg" width="20" alt=""></picture> | [bank-topups](bank-topups.md) | Money from customers' banks: late, returned, or not in the books |
| <picture><source media="(prefers-color-scheme: dark)" srcset="../images/icons/receipt-dark.svg"><img src="../images/icons/receipt-light.svg" width="20" alt=""></picture> | [refunds-payouts-disputes](refunds-payouts-disputes.md) | Money going out |
| <picture><source media="(prefers-color-scheme: dark)" srcset="../images/icons/repeat-dark.svg"><img src="../images/icons/repeat-light.svg" width="20" alt=""></picture> | [subscriptions](subscriptions.md) | Renewals that are late or cannot be handled |
| <picture><source media="(prefers-color-scheme: dark)" srcset="../images/icons/shieldcheck-dark.svg"><img src="../images/icons/shieldcheck-light.svg" width="20" alt=""></picture> | [fraud](fraud.md) | Payments waiting for a decision, and checks that cannot answer |
| <picture><source media="(prefers-color-scheme: dark)" srcset="../images/icons/settings-dark.svg"><img src="../images/icons/settings-light.svg" width="20" alt=""></picture> | [stuck-money-work](stuck-money-work.md) | How anything unfinished recovers by itself, and what to do when it does not |

| | Everything else | |
| --- | --- | --- |
| <picture><source media="(prefers-color-scheme: dark)" srcset="../images/icons/layers-dark.svg"><img src="../images/icons/layers-light.svg" width="20" alt=""></picture> | [platform](platform.md) | Services, the database, and the monitoring itself |
| <picture><source media="(prefers-color-scheme: dark)" srcset="../images/icons/webhook-dark.svg"><img src="../images/icons/webhook-light.svg" width="20" alt=""></picture> | [stripe-events](stripe-events.md) | Stripe's webhooks, and Stripe being down |
| <picture><source media="(prefers-color-scheme: dark)" srcset="../images/icons/mail-dark.svg"><img src="../images/icons/mail-light.svg" width="20" alt=""></picture> | [webhooks-and-emails](webhooks-and-emails.md) | What we tell shops and customers |
| <picture><source media="(prefers-color-scheme: dark)" srcset="../images/icons/trendingup-dark.svg"><img src="../images/icons/trendingup-light.svg" width="20" alt=""></picture> | [service-targets](service-targets.md) | The promises, and how much of each is used up |
| <picture><source media="(prefers-color-scheme: dark)" srcset="../images/icons/users-dark.svg"><img src="../images/icons/users-light.svg" width="20" alt=""></picture> | [personal-data](personal-data.md) | Deleted accounts, old data, and who asks for it |
| <picture><source media="(prefers-color-scheme: dark)" srcset="../images/icons/switches-dark.svg"><img src="../images/icons/switches-light.svg" width="20" alt=""></picture> | [features](features.md) | A feature that turned itself off, and `bin/feature` |
| <picture><source media="(prefers-color-scheme: dark)" srcset="../images/icons/flag-dark.svg"><img src="../images/icons/flag-light.svg" width="20" alt=""></picture> | [status-page](status-page.md) | What everyone reads at `/status`, and how to write there |
| <picture><source media="(prefers-color-scheme: dark)" srcset="../images/icons/bookopen-dark.svg"><img src="../images/icons/bookopen-light.svg" width="20" alt=""></picture> | [reports](reports.md) | The copy of the ledger that shops' reports are read from |
| <picture><source media="(prefers-color-scheme: dark)" srcset="../images/icons/layers-dark.svg"><img src="../images/icons/layers-light.svg" width="20" alt=""></picture> | [lake](lake.md) | The data lake: loads that stopped, and starting it over |

Damaged data, or a lost demo box: [restore-the-database](restore-the-database.md). A whole region lost: [losing-a-region](losing-a-region.md).

## First five minutes

0. If customers will notice, say so on the [status page](status-page.md). It takes a minute.
1. Open Grafana's **Money** dashboard. If the books are not balanced, or any `page` alert names money,
   that comes first, whatever else is broken.
2. Open **Services**: is one route or one service failing, or all of them? All of them means the
   database, Temporal or Kafka; see **Infrastructure**.
3. Did it start with a deploy? Roll back first and look for the cause after:
   `deploy/aws/bin/jw-aws rollback` on the demo box, `kubectl -n jwallet rollout undo deployment/<service>` on kind.
4. For one customer's payment, paste the order or attempt id into **Find a payment**.

## Rules that hold for every incident

- Never write to `ledger.*`, `payments.*` or `funds.*` by hand. Corrections are new journals posted by core.
- Never re-send a charge, refund, transfer or payout "to be safe". The workflows retry with the same
  idempotency key; a new one can move the money twice.
- Restarting a service is safe at any time. Every step is recorded before it is attempted.

## Stop a buyer or a shop

In the ops console, open **Customers**, find them by email, name, shop or any order or payment number, and press **Stop**
beside what they should not do. It asks for a reason (they may be told it) and a note only staff see. **Allow again** on the
same page undoes it. Both take effect on the next request and are in the audit log. It needs the OPERATOR or ADMIN role.

To stop a customer, a shop, a card or a browser at every fraud check instead, use **Fraud, Rules** ([fraud](fraud.md)).

When the console is down, run the same thing where core runs, with your own operator email:

```sh
bin/restrict stop merchant <merchant id> accept_payments card_testing you@example.com    # or receive_payouts
bin/restrict stop buyer <buyer id> send_money stolen_card you@example.com                # or top_up
bin/restrict list merchant <merchant id>
bin/restrict lift merchant <restriction id> you@example.com
kubectl -n jwallet exec service/core -- bin/restrict ...                                 # on Kubernetes
```

The shop sees the reason, so keep it neutral. A stopped buyer can still pay a shop by card.

If a customer cannot be found by name but can by email, their name was saved before names could be searched, or under an
older key: run `bin/encrypt-fields` once where core runs.

## Commands

```sh
# SQL (Compose, then Kubernetes)
make sql
kubectl -n jwallet exec -it cockroach-0 -- ./cockroach sql --insecure -d jwallet
# Run a Temporal schedule now: ledger-integrity, stripe-match, recovery-sweep, status-check, billing ...
docker exec jwallet-temporal-1 sh -c 'temporal schedule trigger --address $(hostname -i):7233 -s ledger-integrity'
kubectl -n jwallet exec deployment/temporal -- sh -c 'temporal schedule trigger --address temporal:7233 -s ledger-integrity'
```

Workflows are visible at http://localhost:8233 (Compose) and http://temporal.jwallet.localhost (k3s).
