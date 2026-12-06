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
| wallet | `Wallet.open`, `Wallet.balance`, `Wallet.transfer`, `Wallet.fund_for_test`, `Wallet.lock_for_movement!` |
| onboarding | `Merchants.create`, `Merchants.find!`, `Merchants.lock_active!` |
| orders | `Orders.create`, `Orders.find!`, `Orders.lock_for_payment!`, `Orders.complete!` |
| funds | `Funds.merchant_pending_account`, `Funds.merchant_pending_balance` |
| payments | `Payments.pay_with_wallet`, `Payments.fee_for` |

## Concurrency rules

- Every connection runs SERIALIZABLE and honours `FOR SHARE` (`Jwallet::Shared::Db::SESSION_SETTINGS`).
  CockroachDB ignores `FOR SHARE` under SERIALIZABLE unless `enable_shared_locking_for_serializable` is on.
- Locks are always taken in this order, so no two transactions can wait on each other in a cycle:
  order (exclusive) → merchant (shared) → wallets (shared, by id) → ledger balances (exclusive, by ledger account id).
- Anything that must be unique is claimed with `INSERT ... ON CONFLICT DO NOTHING` (idempotency keys,
  wallets per owner and currency, ledger accounts), never with a read followed by an insert.
- `CORE_GRPC_THREADS` (default 10) is the only concurrency setting. The database pool is sized from it,
  plus one spare connection.

## Running

```sh
make up migrate seed                      # from the repo root
export DATABASE_URL=postgresql://ruby_core@localhost:26257/jwallet?sslmode=disable
bundle exec rspec                         # unit, database and concurrency specs
bundle exec packwerk check                # pack boundaries
JWALLET_ALLOW_TEST_FUNDING=1 bin/core     # gRPC on :50051
```

Specs tagged `:db` are skipped when `DATABASE_URL` is unset; CI always runs them.
