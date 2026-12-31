# Restore the database

For the public demo box (`deploy/aws`). Backups hold every CockroachDB table, user and setting: a full copy
each day, changes every 15 minutes, 14 days kept. So at worst the last 15 minutes are lost.

## Something damaged the data

1. Find a time just before the damage, in UTC.
2. `deploy/aws/bin/jw-aws backup restore '2026-12-29 08:38:26'`

The site is down while it runs, about two minutes for a small database. It stops the services, moves the
current data to `before-restore-<time>` on the same disk, restores, checks that the ledger balances,
applies any newer migrations and starts the services. If the ledger does not balance it leaves the services
stopped and says so. Backups start again, with a full one, within about five minutes.

Damage from the last few minutes may not be in a backup yet. Wait for the next quarter hour, so that the
copy covers the time you want.

## The box is gone

You need `deploy/aws/.state/keys.env`, and `deploy/aws/tofu/terraform.tfstate`, which knows the bucket. `tofu`
only replaces what is missing, so the bucket and the address stay the same.

1. `deploy/aws/bin/jw-aws up`
2. `deploy/aws/bin/jw-aws deploy`. This starts an empty app, which begins its own backups in the same bucket.
3. `deploy/aws/bin/jw-aws backup restore '<a time while the old box was still working>'`. Give the time:
   without one you would restore the empty app.

## What a restore does not bring back

- **`keys.env`.** Columns encrypted with `JWALLET_FIELD_KEYS` are unreadable without it.
- **Temporal's history.** On the same box, workflows that started after the restore point carry on and may
  report that they cannot find their payment. On a new box, running workflows are gone; the sweeper
  schedules start payments and refunds again within five minutes.
- **Kafka.** The changefeeds are recreated and send every outbox event again. Consumers skip event ids they
  have already handled.
- **Database logins.** The users come back with old passwords. The restore has Vault make new ones before the services start.
- **Stripe.** Payments made after the restore point still exist there. The hourly match lists them as
  exceptions: [stripe-reconciliation-exception.md](stripe-reconciliation-exception.md).
  The offline fake keeps its own data on the box's disk, so on a new box it knows none of the old payments
  and connected accounts, and payouts to those accounts fail.

## The ledger log

The log of sealed journals went back in time with everything else, while people hold receipts that are newer. It
cannot go on as if nothing had happened, and it should not: start a new one and say why. Everybody who checks a
receipt is shown the reason.

`kubectl -n jwallet exec deployment/core-ledger-log -- bundle exec bin/ledger-log start-over "The database was restored to 08:38 on 29 December after a disk failed."`

## The reports' copy

ClickHouse still has what happened after the restore point. Fill it again:

`kubectl -n jwallet exec deployment/core-reports-feed -- bundle exec bin/reports-feed start-over "The database was restored."`

## The data lake

Where one runs, it too has what happened after the restore point. `kubectl -n jwallet exec deployment/lake -- jwallet-lake start-over`, and
its next load reads everything again.

## Getting the disk space back

Once you are sure of the restored data:
`kubectl -n jwallet exec cockroach-0 -- sh -c 'rm -r /cockroach/cockroach-data/before-restore-*'`
