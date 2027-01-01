# The data lake

A copy of the full history for analytical queries ([decision 0040](../architecture/0040-a-lake-for-all-of-history.md), [how to use
it](../../python/lake/README.md)). Nothing in the app reads it, so none of this is urgent and no money is involved.

In the commands below, `lake` stands for `docker exec jwallet-lake-1 jwallet-lake`, or on Kubernetes
`kubectl -n jwallet exec deployment/lake -- jwallet-lake`.

## LakeBehind

**Means.** No new data has reached the lake for half an hour. Its data is correct as of the last load.

**Confirm.** The log of `lake` says why a load failed; every load is tried again after five minutes. If there is no error, the
database has not sent a new resolved timestamp: `SHOW CHANGEFEED JOBS` must list nine jobs with sink `external://lake_landing/...`
that are `running`, and their `high_water_timestamp` must move.

**Do.** Restore the failed component: `lake-storage`, the database, or `lake` itself. No data is lost in the meantime. If the
storage lost its disk ("Location does not exist" in the log), [start over](#starting-over). A changefeed that was cancelled or
failed is recreated by the next load, which also reads the missed changes. A paused one is not resumed automatically, because it
was paused deliberately: `RESUME JOB <id>`. "another load is running" for more than a minute means that there are two; stop one.

## LakeRefuses

**Means.** In the new data, a journal does not sum to zero, has no lines, or refers to an unknown account. The load was not
published, so readers still see the last valid one.

**Confirm.** The log says which of these, and how many. Then check whether the database has the same problem:

```sql
SELECT journal_id, currency, sum(amount) FROM ledger.postings GROUP BY 1, 2 HAVING sum(amount) != 0 LIMIT 10;
```

**Do.** If the ledger itself is wrong, handle that first: go to [ledger](ledger.md). If it is correct, the lake missed data: keep
the files (`lake-data`) for the investigation, then [start over](#starting-over).

## LakeDiffers

**Means.** Once a day every row is compared with the database as of the same moment, and the rows of at least one table and day
did not match.

**Confirm.** `lake check` compares again and lists the days. The last results are in `lake.checks`.

**Do.** If ledger rows were changed manually, or the database was restored, the lake still contains the earlier data: [start
over](#starting-over). `rows_that_name_somebody_who_left` means that a deleted customer's id is still there: `lake load` removes
it. If it does not, that is a bug.

## LakeLeavesFieldsOut

**Means.** Core sends a field that is not in the event's schema in `ruby/gems/jwallet-shared/events`. The lake never stores
unknown fields, because they could contain personal data.

**Do.** Add the field to the schema ([how](../architecture/0026-events-have-fixed-shapes.md)), classify it in
`python/lake/src/jwallet_lake/events.py` as personal or not, and release both. To load the field for past events, start over.

## Starting over

This is always safe: everything in the lake comes from the database, which keeps the full history. Do it after [restoring the
database](restore-the-database.md).

`lake start-over`, and the next load deletes the copy and reads everything again (measured: [the
scorecard](../scorecard.md#the-data-lake)).

## Disabling it

Stop `lake`, then run `jwallet-lake stop` once to end its changefeeds. Otherwise the database keeps writing files, or, if the
storage is gone too, retains old row versions for changefeeds that cannot deliver them.
