# Database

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

`deploy/k8s/scripts/release.sh` stops when a pending migration drops, renames, retypes or tightens
something. `ALLOW_BREAKING=1` overrides it for the second release of a pair.

Large backfills belong in their own migration, in batches, not in the one that adds the column.
Parallel branches pick numbers from different ranges; the file name is what is recorded, so never rename
an applied file.

A migration that changes how balances are stored must also replace, in the same file, the views that add
them up: `ledger.account_totals` (reconciliation) and `monitoring.*` (alerts). Both keep running across a
deploy, and would report missing money until they were restarted.
