# <picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/icons/layers-dark.svg"><img src="../docs/images/icons/layers-light.svg" width="26" alt=""></picture> Database

`migrations/` runs once each, in name order, through `migrate.sh`, which records them in
`public.schema_migrations`. `seeds/` works the same way. `make migrate seed` applies both locally.

## Migrations must be backward compatible

During a deploy the old and new pods run side by side, and a rollback runs the old code on the new schema. So a migration may only
add. To remove or change something, use two releases:

| Change | First release | A later release |
| --- | --- | --- |
| Drop a column or table | Stop using it | Drop it |
| Rename a column | Add the new one, write both, copy old rows | Read the new one, then drop the old |
| Make a column required | Add it with a default, or fill it in | `SET NOT NULL` |
| Change a type | Add a new column of that type | As for a rename |

`make check-migrations` runs before merging and names any statement that breaks this rule. For the second release of a pair, add a
comment above the statement that says why it is safe now:

```sql
-- safe: nothing has read this column since 0410
ALTER TABLE orders.orders DROP COLUMN IF EXISTS old_note;
```

`deploy/k8s/scripts/release.sh` runs the same check on pending migrations, and `ALLOW_BREAKING=1` overrides it.

## Migrations must be idempotent

A run can be interrupted, and CockroachDB commits each schema change separately, so the next run starts the same file from the
top. Every statement needs `IF NOT EXISTS`, `IF EXISTS` or `ON CONFLICT DO NOTHING`; a changed constraint is
`DROP CONSTRAINT IF EXISTS`, then `ADD CONSTRAINT`. `make check-migrations` also runs every file twice on an empty database. That
is the only check that a new database can still be built: numbers come from ranges, so a file can be merged after another one and
still run before it.

Avoid `CONFIGURE ZONE` on a single table or index. A multi-region database refuses it, so any object that has it must also be
dropped and recreated in `regions.sql`, as the index of 0161 is. A test in `python/tests/test_regions.py` fails when it is not.

Two runs at the same time are safe: the second waits for the first (`public.schema_lock`).

Large backfills belong in their own migration, in batches, not in the one that adds the column. Parallel branches use different
number ranges. The file name is what is recorded, so never rename an applied file.

A migration that changes how balances are stored must also replace, in the same file, the views that total them:
`ledger.account_totals` (reconciliation) and `monitoring.*` (alerts). Both keep running during a deploy and would otherwise report
missing money until they were restarted.

## Queries must not scan whole tables

Full table scans are fast on a small database, so no other test detects them. With 20 million payments a refund took minutes,
because the index on a payment's order covered only successful payments and the refund queried all of them. `make check-queries`
runs core's specs on an empty database whose statistics say that every table has twenty million rows, and lists the queries that
would scan a whole table. Add an index, or give the reason it is acceptable in `queries_allowed.txt`. Run it after adding a query
or an index. Queries that no spec runs are not checked.

## Multiple regions

`regions.sql` replicates the database across three regions, so that it survives the loss of any one
([0035](../docs/architecture/0035-losing-a-region-loses-nothing.md)). It is not a migration. Run it by hand, once, on servers that
were started with their region set. For a new database, run the migrations first: afterwards each schema change waits for round
trips between regions, and all migrations together took over ten minutes instead of four. `regions_check.sql` reports whether the
database would survive the loss of a region now.
