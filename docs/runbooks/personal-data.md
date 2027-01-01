# Personal data

An hourly workflow, `PersonalDataSweep` (schedule `personal-data`), deletes accounts after their two-week waiting period and
removes data older than `ruby/core/packs/personal_data/config/retention.yml` allows. `/personal-data` in the ops console shows
both.

## OldDataNotRemoved

**Means.** At least one retention rule last ran over two days ago. This violates the privacy page. No money is at risk.

**Confirm.** `SELECT rule, ran_at, removed, more FROM personal_data.cleanups ORDER BY ran_at;` All rows old: the workflow does not
run. One row old: that rule fails.

**Do.** Open `personal-data-sweep` in Temporal. No recent run: check that `orchestrator` is up, then run its `bin/schedules`. Runs that
fail: the activity's error names the table. `DeletionFailed` means single accounts could not be deleted; core logs the error's class,
and the sweep tries them again each hour.

## Requests for data access or deletion

Customers do this themselves in the wallet, under Account. If they cannot sign in, first verify that the email address is theirs:
reply in the help desk, which sends the reply to that address. Never send personal data by email.

An account is not deleted while money, a payment, a refund, a dispute, a subscription or a restriction set by staff is open. Once
that is resolved, the account is deleted the next day.

## Requests from courts or authorities

An ADMIN opens `/personal-data`, enters the account number and the reason. Both are in the audit log. After five years the data is
deleted.

## Refunds to a deleted account

The money is in the wallet of that account number, and nobody can sign in to it. Identify the person with the lookup above and
agree with them on where to send it.
