# Personal data

An hourly workflow, `PersonalDataSweep` (schedule `personal-data`), deletes accounts whose two weeks are over and removes data
older than `ruby/core/packs/personal_data/config/retention.yml` allows. `/personal-data` in the ops console shows both.

## OldDataNotRemoved

**Means.** Some kind of old data was last cleaned up over two days ago. The privacy page promises otherwise. No money is at risk.

**Confirm.** `SELECT rule, ran_at, removed, more FROM personal_data.cleanups ORDER BY ran_at;` All rows old: the workflow does not
run. One row old: that rule fails.

**Do.** Open `personal-data-sweep` in Temporal. No recent run: check that `orchestrator` is up, then run its `bin/schedules`. Runs that
fail: the activity's error names the table. `DeletionFailed` means single accounts could not be deleted; core logs the error's class,
and the sweep tries them again each hour.

## Someone asks what we hold, or to be deleted

They do it themselves in the wallet, under Account. If they cannot sign in, first make sure that the address is theirs: answer
in the help desk, which mails that address. Never send a person's data by email.

An account is not deleted while money, a payment, a refund, a dispute, a subscription or a stop by our staff is open. Settle that, and it goes
the next day.

## A court or an authority asks who an account belonged to

An ADMIN opens `/personal-data`, enters the account number and the reason. Both are in the audit log. After five years nothing is left.

## A refund reached a deleted account

The money is in the wallet of that account number, and nobody can sign in to it. Find the person with the look-up above and agree
with them where it goes.
