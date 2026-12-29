# jwallet-ops

Read-only queries and GraphQL schema behind the ops console (`web/app/(ops)`):

| Screen | Reads |
| --- | --- |
| Reconciliation | `recon.exceptions` (open items with value, age and owner, totals by kind and age bucket), `recon.runs` |
| Disputes | `cases.disputes`, `cases.dispute_events`, `cases.dispute_movements` |
| Customers | One buyer's or shop's timeline, from the tables that own each event (`queries/timeline.rb`) |
| Audit log (ADMIN) | `audit.events` |
| Ledger lookup | `ledger.journals`, `ledger.postings`, `ledger.ledger_accounts` by journal id, reference id or `type:id` |

It connects as `ops_reader` (`db/migrations/0030_ops_reader.sql`), a role with SELECT only, and every
session is also `default_transaction_read_only` with a statement timeout. The schema has no mutations:
assigning an exception owner, submitting dispute evidence and every money change go through the service
that owns the data. Finding a customer, and stopping or allowing what they do, goes to core's `SupportService` through
edge_api's `/ops/customers`, because names are encrypted and only core has the key.

`Jwallet::Ops::GraphqlApp` is a Rack app that edge_api mounts at `/ops/graphql`. It checks two things and
refuses everything when either is missing: the bearer token (`OPS_API_TOKEN`), which proves the caller is the
web server, and the `X-Ops-Session` header, which says which operator is asking. edge_api resolves the session
through core's `OperatorsService`, which also writes each view to the audit log. It connects to the database on
first use, so edge_api boots without `OPS_DATABASE_URL`.

Operators are created on the command line, in `ruby/core`:

```sh
bin/operator create ada@example.com "Ada" ADMIN   # prints a password and an authenticator link, once
bin/operator reset ada@example.com
bin/operator disable ada@example.com
```

VIEWER reads the console, OPERATOR also sees customers' details in full and may stop or allow what they do, ADMIN also reads the audit log.

Specs need CockroachDB: fixtures are written as root, queries run as `ops_reader`.

```sh
ADMIN_DATABASE_URL=postgresql://root@localhost:26257/jwallet?sslmode=disable \
OPS_DATABASE_URL=postgresql://ops_reader@localhost:26257/jwallet?sslmode=disable bundle exec rspec
```
