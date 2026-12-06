# jwallet-ops

Read-only queries and GraphQL schema behind the ops console (`web/app/(ops)`):

| Screen | Reads |
| --- | --- |
| Reconciliation | `recon.exceptions` (open items with value, age and owner, totals by kind and age bucket), `recon.runs` |
| Disputes | `cases.disputes`, `cases.dispute_events`, `cases.dispute_movements` |
| Ledger lookup | `ledger.journals`, `ledger.postings`, `ledger.ledger_accounts` by journal id, reference id or `type:id` |

It connects as `ops_reader` (`db/migrations/0030_ops_reader.sql`), a role with SELECT only, and every
session is also `default_transaction_read_only` with a statement timeout. The schema has no mutations:
assigning an exception owner, submitting dispute evidence and every money change go through the service
that owns the data.

`Jwallet::Ops::GraphqlApp` is a Rack app guarded by a bearer token (`OPS_API_TOKEN`); with no token set
it refuses everything. edge_api mounts it at `/ops/graphql` and it connects to the database on first use,
so edge_api boots without `OPS_DATABASE_URL`. It also runs on its own:

```sh
make up migrate
cd ruby/gems/jwallet-ops && bundle install
OPS_DATABASE_URL=postgresql://ops_reader@localhost:26257/jwallet?sslmode=disable \
OPS_API_TOKEN=dev-ops-token bundle exec rackup -p 4100
# then, in web/: OPS_API_URL=http://localhost:4100 OPS_API_TOKEN=dev-ops-token npm run dev
```

Specs need CockroachDB: fixtures are written as root, queries run as `ops_reader`.

```sh
ADMIN_DATABASE_URL=postgresql://root@localhost:26257/jwallet?sslmode=disable \
OPS_DATABASE_URL=postgresql://ops_reader@localhost:26257/jwallet?sslmode=disable bundle exec rspec
```

`spec/support/contract_tables.sql` creates the `cases` tables and extra `recon.exceptions` columns that
the dispute and reconciliation PRs add, with `IF NOT EXISTS`, so the specs run before those migrations
land and against the real tables after. Delete it once both have merged.
