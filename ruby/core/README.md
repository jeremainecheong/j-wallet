# core

The single writer of money tables, served over gRPC (`jwallet.core.v1`). Plain Ruby with Sequel
(ADR 0007), no Rails.

Each folder in `packs/` is one domain. Its `app/public` folder is the API other packs may call, and
`app/services` holds its internals. `bundle exec packwerk check` enforces both the declared
dependencies in each `package.yml` and that privacy. Zeitwerk loads the packs (`lib/jwallet/core.rb`).

| Pack | Public API so far |
| --- | --- |
| ledger | `Ledger.post` (balanced journal, ordered row locks, funds check), `Ledger.open_account`, `Ledger.balance` |
| integration | `Idempotency.run` (claim key and effect in one transaction, replay stored response) |
| wallet | `Wallet.open`, `Wallet.balance`, `Wallet.transfer`, `Wallet.fund_for_test` |

## Running

```sh
make up migrate seed                      # from the repo root
export DATABASE_URL=postgresql://ruby_core@localhost:26257/jwallet?sslmode=disable
bundle exec rspec                         # unit, database and concurrency specs
bundle exec packwerk check                # pack boundaries
JWALLET_ALLOW_TEST_FUNDING=1 bin/core     # gRPC on :50051
```

Specs tagged `:db` are skipped when `DATABASE_URL` is unset; CI always runs them.
