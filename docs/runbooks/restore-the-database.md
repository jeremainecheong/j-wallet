# Restore the database

For the public demo server (`deploy/aws`). Backups contain every CockroachDB table, user and setting: a full backup each day,
incremental backups every 15 minutes, kept for 14 days. So at most the last 15 minutes are lost.

## Corrupted data

1. Find a time just before the corruption, in UTC.
2. `deploy/aws/bin/jw-aws backup restore '2026-12-29 08:38:26'`

The site is down while it runs, about two minutes for a small database. It stops the services, moves the current data to
`before-restore-<time>` on the same disk, restores, checks that the ledger balances, applies any newer migrations and starts the
services. If the ledger does not balance, it keeps the services stopped and reports it. Backups resume, with a full one, within
about five minutes.

Data from the last few minutes may not be in a backup yet. Wait for the next quarter hour, so that the backup covers the required
time.

## Lost server

You need `deploy/aws/.state/keys.env`, and `deploy/aws/tofu/terraform.tfstate`, which records the bucket. `tofu` only recreates
missing resources, so the bucket and the address stay the same.

1. `deploy/aws/bin/jw-aws up`
2. `deploy/aws/bin/jw-aws deploy`. This starts an empty app, which starts its own backups in the same bucket.
3. `deploy/aws/bin/jw-aws backup restore '<a time while the old box was still working>'`. The time is required: without it you
   would restore the empty app.

## What a restore does not include

- **`keys.env`.** Columns encrypted with `JWALLET_FIELD_KEYS` are unreadable without it.
- **Temporal's history.** On the same server, workflows that started after the restore point continue and may report that they
  cannot find their payment. On a new server, running workflows are lost; the sweeper schedules start payments and refunds again
  within five minutes.
- **Kafka.** The changefeeds are recreated and send every outbox event again. Consumers skip event ids they
  have already handled.
- **Database logins.** The users are restored with old passwords. The restore procedure makes Vault create new ones before the
  services start.
- **Stripe.** Payments made after the restore point still exist there. The hourly match lists them as exceptions:
  [stripe-reconciliation-exception.md](stripe-reconciliation-exception.md). The offline Stripe fake stores its data on the
  server's disk, so on a new server it has none of the old payments and connected accounts, and payouts to those accounts fail.

## The ledger log

The log of sealed journals was restored to the same point in time, while customers hold newer receipts. So it cannot be continued:
start a new one and give a reason. The reason is shown to everybody who verifies a receipt.

`kubectl -n jwallet exec deployment/core-ledger-log -- bundle exec bin/ledger-log start-over "The database was restored to 08:38 on 29 December after a disk failed."`

## The reports' copy

ClickHouse still contains data from after the restore point. Rebuild it:

`kubectl -n jwallet exec deployment/core-reports-feed -- bundle exec bin/reports-feed start-over "The database was restored."`

## The data lake

If one is running, it also contains data from after the restore point. Run
`kubectl -n jwallet exec deployment/lake -- jwallet-lake start-over`, and the next load reads everything again.

## Freeing disk space

Once the restored data has been verified:
`kubectl -n jwallet exec cockroach-0 -- sh -c 'rm -r /cockroach/cockroach-data/before-restore-*'`
