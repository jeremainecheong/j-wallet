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
| orders | `Orders.create`, `Orders.find!`, `Orders.lock_for_payment!`, `Orders.complete!`, `Orders.approve!`, `Orders.reopen!`, `Orders.void!` |
| funds | `Funds.merchant_pending_account`, `Funds.merchant_pending_balance` |
| payments | `Payments.pay_with_wallet`, `Payments.fee_for`; card payments in `Payments::CardPayments` (`start`, `apply_payment_intent`, `mark_unknown`, `fail`, `request_capture`, `request_void`, `apply_stripe_event`, `insert_attempt!`, `register_settlement`, `card_payment_for_intent`); `Payments::StripeSettlements.post_available` |

## Card payments

Core never calls Stripe. PaymentWorkflow (orchestrator + stripe_bridge) does, and reports every PaymentIntent
it sees to `CardPaymentsService` (proto `jwallet/core/v1/card_payments.proto`):

- One `payments.payment_attempts` row is one Stripe PaymentIntent; the attempt id prefixes every Stripe
  idempotency key, and at most one attempt per order may be live or captured.
- Attempts only move forward (PENDING → REQUIRES_ACTION → AUTHORIZED → CAPTURE_REQUESTED → CAPTURED, or DECLINED,
  FAILED, CANCELED). The API response, a lookup and the webhook for the same PaymentIntent therefore take effect once.
- A lost Stripe response makes the attempt UNKNOWN. It is resolved by retrieving the PaymentIntent or by its
  webhook, never by a new attempt, so the order stays APPROVED and cannot be paid again meanwhile.
- A capture posts one journal: platform `stripe_pending` −amount, merchant `pending` +(amount − fee),
  platform `fee_revenue` +fee, and writes a `payments.payments` row with method CARD.
- `bin/stripe-settlements` moves captured money from `stripe_pending` to `stripe_available` (booking Stripe's fee
  to `stripe_fees`) once a mirrored balance transaction's `available_on` has passed, once per Stripe txn id.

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
