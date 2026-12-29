# Runbooks

Every alert links to its entry here. An entry says what the alert means for buyers and merchants, how to
confirm it, what to do and what never to do. `observability/check.sh` fails if an alert has no entry.

| Page | Alerts about |
| --- | --- |
| [stuck-money-work](stuck-money-work.md) | No alert: how anything unfinished recovers by itself, and what to do when it does not |
| [ledger](ledger.md) | The books: balance, overdrafts, drift |
| [reconciliation](reconciliation.md) | Checking ourselves against Stripe |
| [card-payments](card-payments.md) | Payments that are unknown, stuck or declined |
| [bank-topups](bank-topups.md) | Money from buyers' banks: late, returned, or not in the books |
| [fraud](fraud.md) | Payments that wait for a decision, and checks that cannot answer |
| [subscriptions](subscriptions.md) | Renewals that are late or cannot be handled |
| [refunds-payouts-disputes](refunds-payouts-disputes.md) | Money going out |
| [stripe-events](stripe-events.md) | Stripe's webhooks and Stripe being down |
| [webhooks-and-emails](webhooks-and-emails.md) | What we tell merchants and buyers |
| [personal-data](personal-data.md) | Deleted accounts, old data, and who asks for it |
| [service-targets](service-targets.md) | Error budgets |
| [status-page](status-page.md) | No alert: what everyone reads at /status, and how to write there |
| [platform](platform.md) | Services, database, monitoring itself |

Damaged data, or a lost demo box: [restore-the-database](restore-the-database.md).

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

To stop a customer, a shop, a card or a browser at every fraud check instead, use **Fraud, Rules and lists** ([fraud](fraud.md)).

When the console is down, run the same thing where core runs, with your own operator email:

```sh
bin/restrict stop merchant <merchant id> accept_payments card_testing you@example.com    # or receive_payouts
bin/restrict stop buyer <buyer id> send_money stolen_card you@example.com                # or top_up
bin/restrict list merchant <merchant id>
bin/restrict lift merchant <restriction id> you@example.com
kubectl -n jwallet exec deployment/core -- bin/restrict ...                              # on Kubernetes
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
