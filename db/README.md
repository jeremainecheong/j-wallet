# <picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/icons/layers-dark.svg"><img src="../docs/images/icons/layers-light.svg" width="26" alt=""></picture> Database

`migrations/` runs once each, in name order, through `migrate.sh`, which records them in
`public.schema_migrations`. `seeds/` works the same way. `make migrate seed` applies both locally.

## Migrations must suit two versions of the code

During a deploy the old and new pods run side by side, and a rollback puts the old code back on the
new schema. So a migration may only add. To remove or change something, use two releases:

| Change | First release | A later release |
| --- | --- | --- |
| Drop a column or table | Stop using it | Drop it |
| Rename a column | Add the new one, write both, copy old rows | Read the new one, then drop the old |
| Make a column required | Add it with a default, or fill it in | `SET NOT NULL` |
| Change a type | Add a new column of that type | As for a rename |

`make check-migrations` runs before merging and says which statement breaks this. For the second
release of a pair, say above the statement why it is fine now:

```sql
-- safe: nothing has read this column since 0410
ALTER TABLE orders.orders DROP COLUMN IF EXISTS old_note;
```

`deploy/k8s/scripts/release.sh` runs the same check on what is pending, and `ALLOW_BREAKING=1` overrides it.

## Migrations must be repeatable

A run can be cut off halfway, and CockroachDB commits each schema change by itself, so the next run
starts the same file from the top. Every statement needs `IF NOT EXISTS`, `IF EXISTS` or
`ON CONFLICT DO NOTHING`; a changed rule is `DROP CONSTRAINT IF EXISTS`, then `ADD CONSTRAINT`.
`make check-migrations` also runs every file twice on an empty database of its own. That is the only place
that shows whether a new database can still be built: numbers come from ranges, so a file can be merged
after another one and still run before it.

Avoid `CONFIGURE ZONE` on one table or index. A database over several regions refuses it, so whatever has it must also be put
aside and brought back in `regions.sql`, as the index of 0161 is. A test in `python/tests/test_regions.py` notices when it is not.

Two runs at the same time are safe: the second waits for the first (`public.schema_lock`).

Large backfills belong in their own migration, in batches, not in the one that adds the column.
Parallel branches pick numbers from different ranges; the file name is what is recorded, so never rename
an applied file.

A migration that changes how balances are stored must also replace, in the same file, the views that add
them up: `ledger.account_totals` (reconciliation) and `monitoring.*` (alerts). Both keep running across a
deploy, and would report missing money until they were restarted.

## Queries must not read a whole table

On a small database such a query is quick, so no other test notices. With 20 million payments a refund took minutes,
because the index on a payment's order covered only the payments that had succeeded, and the refund asked for all of
them. `make check-queries` runs core's specs on an empty database that believes every table has twenty million rows,
and lists the queries that would then read all of one. Add an index, or say in `queries_allowed.txt` why it is fine.
Run it after adding a query or an index. Queries that no spec runs are not seen.

## Several regions

`regions.sql` spreads the database over three regions, so that any one can be lost
([0035](../docs/architecture/0035-losing-a-region-loses-nothing.md)). It is not a migration and runs by hand, once, on servers that were
started with their region. Put a new database in regions after its migrations, not before: each change of a table then waits
for trips between regions, and all of them together took over ten minutes instead of four. `regions_check.sql` says whether a region
could be lost right now.
