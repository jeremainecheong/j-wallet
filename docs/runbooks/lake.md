# The data lake

A copy of all of history for big questions ([decision 0039](../architecture/0039-a-lake-for-all-of-history.md),
[how to use it](../../python/lake/README.md)). Nothing in the app reads it, so none of this is urgent and no money is involved.

In the commands below, `lake` stands for `docker exec jwallet-lake-1 jwallet-lake`, or on Kubernetes
`kubectl -n jwallet exec deployment/lake -- jwallet-lake`.

## LakeBehind

**Means.** Nothing new has reached the lake for half an hour. Its answers are right, as of the last load.

**Confirm.** The log of `lake` says why a load failed; every load is tried again after five minutes. If it says nothing, the
database has not sent its promise that everything up to a moment is there: `SHOW CHANGEFEED JOBS` must list nine jobs
with sink `external://lake_landing/...` that are `running`, and their `high_water_timestamp` must move.

**Do.** Bring back what is away: `lake-storage`, the database, or `lake` itself. Nothing is lost meanwhile. If the storage lost its disk ("Location does not
exist" in the log), [start over](#starting-over). A changefeed that was
cancelled or failed is made again by the next load, which also reads what it missed. A paused one is
left alone, because somebody meant it: `RESUME JOB <id>`. "another load is running" for more than a minute means that there are two;
stop one.

## LakeRefuses

**Means.** Of what arrived, a journal does not cancel out, has no lines, or names an unknown account. The load was
not published, so whoever reads the lake sees the last good one.

**Confirm.** The log says which of these, and how many. Then ask the database whether it is so there too:

```sql
SELECT journal_id, currency, sum(amount) FROM ledger.postings GROUP BY 1, 2 HAVING sum(amount) != 0 LIMIT 10;
```

**Do.** If the books themselves are wrong, this is the smaller problem: go to [ledger](ledger.md). If they are right, the lake missed something:
keep the files (`lake-data`) for whoever looks into it, then [start over](#starting-over).

## LakeDiffers

**Means.** Once a day every row is compared with the database as of the same moment, and on some days of some table they were not the same.

**Confirm.** `lake check` compares again and lists the days. The last results are in `lake.checks`.

**Do.** Were rows of the ledger changed by hand, or was the database restored? Then the lake is right about the past and wrong about now:
[start over](#starting-over). `rows_that_name_somebody_who_left` means that a deleted customer's id is still there:
`lake load` takes it out, and it is a bug if it does not.

## LakeLeavesFieldsOut

**Means.** Core sends a field that the event's file in `ruby/gems/jwallet-shared/events` does not name. The lake never
keeps a field it does not know, because it could be somebody's name.

**Do.** Add the field to the shape ([how](../architecture/0026-events-have-fixed-shapes.md)), decide in `python/lake/src/jwallet_lake/events.py` whether it says
something about a person, and release both. For the past, start over.

## Starting over

Always safe: everything in the lake comes from the database, which keeps it all. Do it after
[restoring the database](restore-the-database.md).

`lake start-over`, and the next load throws the copy away and reads everything again (measured: [the scorecard](../scorecard.md#the-data-lake)).

## Switching it off

Stop `lake`, then run `jwallet-lake stop` once to end its changefeeds. Without that the database goes on writing files, or, when the storage is gone too,
keeps old versions of rows for feeds that cannot get rid of them.
