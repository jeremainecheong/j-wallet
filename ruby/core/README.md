# <picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/icons/scale-dark.svg"><img src="../../docs/images/icons/scale-light.svg" width="26" alt=""></picture> core

The single writer of money tables, served over gRPC (`jwallet.core.v1`). Plain Ruby with Sequel
(ADR 0007), no Rails.

Each folder in `packs/` is one domain. Its `app/public` folder is the API other packs may call, and
`app/services` holds its internals. `bundle exec packwerk check` enforces both the declared
dependencies in each `package.yml` and that privacy. Zeitwerk loads the packs (`lib/jwallet/core.rb`).

| Pack | Public API so far |
| --- | --- |
| ledger | `Ledger.post` (balanced journal, ordered row locks, funds check), `Ledger.open_account`, `Ledger.balance` / `Ledger.balances` |
| integration | `Idempotency.run` (claim key and effect in one transaction, replay stored response) |
| risk | `Risk.check` (scores a payment, top-up, transfer or payout before it happens), `Risk::Reviews`, `Risk::Replay` ([ADR 0016](../../docs/architecture/0016-fraud-checks.md)) |
| wallet | `Wallet.open`, `Wallet.balance`, `Wallet.transfer`, `Wallet.fund_for_test`, `Wallet.lock_for_movement!` |
| requests | `MoneyRequests.create` (request from one person or split a bill), `pay`, `decline`, `remind`, `close`, `unblock`, and the reads `ask!`, `asks`, `incoming`, `find!`, `blocked` |
| onboarding | `Merchants.create`, `Merchants.find!`, `Merchants.lock_active!` |
| placement | `Placement.write` / `Placement.read` (run a block on the cluster a shop lives on), `Placement.pay_with_wallet`, `Placement.refund`, `Placement.move` ([ADR 0025](../../docs/architecture/0025-a-shop-can-change-databases-while-it-sells.md)) |
| features | `Features.require!`, `Features.use?`, `Features.on?` (does this shop have the feature), `Features.trying`, `bin/feature` ([ADR 0027](../../docs/architecture/0027-features-have-switches.md)) |
| orders | `Orders.create`, `Orders.find!`, `Orders.lock_for_payment!`, `Orders.complete!`, `Orders.approve!`, `Orders.reopen!`, `Orders.void!`, `Orders.lock!`, `Orders.transition!` |
| funds | `Funds.merchant_pending_account`, `Funds.merchant_pending_balance` |
| invoices | `Invoices` (a shop's drafts, sending, settings and lists), `Invoices::Customer` (the customer's view, payment and response), `Invoices::Elsewhere` (payments received outside jwallet), `Invoices::Reminders`; see its README |
| payments | `Payments.pay_with_wallet`, `Payments.fee_for`; card payments in `Payments::CardPayments` (`start`, `apply_payment_intent`, `mark_unknown`, `fail`, `request_capture`, `request_void`, `apply_stripe_event`, `insert_attempt!`, `register_settlement`, `card_payment_for_intent`); `Payments::StripeSettlements.post_available` |
| funding | `FundingPlans.options`, `FundingPlans.approve`, `FundingPlans.execute`, `FundingPlans.find!`, `FundingPlans.latest_for_order`; `Topups.start`, `Topups.find!`; `BankAccounts`, `BankTopups` and `AutoTopups` (a buyer's bank accounts, top-ups from them, and the rule that tops up a low balance); `Funding.register_settlements!` (boot) |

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
- Stripe refuses card charges under $0.50, so card payments, card legs and top-ups below that are refused before
  the order is approved (`Payments::CardPayments::MINIMUM`).
- `bin/stripe-settlements` moves captured money from `stripe_pending` to `stripe_available` (booking Stripe's fee
  to `stripe_fees`) once a mirrored balance transaction's `available_on` has passed, once per Stripe txn id.

## Top-ups and split funding

`FundingService` (proto `jwallet/core/v1/funding.proto`) adds card top-ups and funding plans on top of card payments:

- A top-up creates a TOPUP card attempt and a `wallet.topups` row and moves no money. On capture the wallet is
  credited from platform `stripe_pending`, so stored value is always backed by money Stripe reports it holds.
- A bank top-up (`BankTopups`) is the same with `method = 'BANK'`. Its attempt is PROCESSING for days; part of the money is
  credited to the wallet early through `bank_in_transit`, and any shortfall after a returned payment is owed (`Wallet::Owed`,
  `wallet.debts`). Rules and journals: [ADR 0011](../../docs/architecture/0011-bank-top-ups.md).
- Planning (`PlanFunding`) offers wallet, card and split plans from the current balance and reserves nothing.
  Approval records the buyer's choice (`orders.funding_plans`) and marks the order APPROVED.
- Execution follows the approved plan only. A wallet-only plan pays at once. Otherwise the wallet leg moves to the
  wallet's `held` ledger account and the card leg becomes a card attempt. If the balance no longer covers the wallet
  leg, execution fails; it never shifts the amount onto the card.
- On capture each leg is paid by its own journal and `payments.payments` row (CARD books like a plain capture);
  the fee is the fee on the whole order. On decline the hold is released, the plan FAILS and the order reopens so
  the buyer can choose again. UNKNOWN keeps the hold until Stripe's answer is known.

## Money requests

`MoneyRequestsService` (proto `jwallet/core/v1/requests.proto`) stores requests for money between people:

- An ask (`wallet.asks`) holds one request (`wallet.money_requests`) per person, and the shares plus the asker's own share equal
  the total to the cent. People are identified by email address, so someone without an account can be asked, and the response
  never reveals whether they have one.
- Paying is one `Wallet.transfer` in the transaction that marks the request PAID, so the usual limits apply and a request is paid
  only once, however often it is retried.
- A request expires after 14 days. There is no cleanup job: OPEN past `expires_at` reads as EXPIRED.
- Splitting an order cannot ask for more than was paid, less refunds and what is already asked for.
- Blocking is not disclosed: the asker's requests to that address look open but are never shown or emailed.
- The mailer acts on the events `wallet.request.created`, `.reminded` and `.declined`.

## Concurrency rules

- Every connection runs SERIALIZABLE and honours `FOR SHARE` (`Jwallet::Shared::Db::SESSION_SETTINGS`).
  CockroachDB ignores `FOR SHARE` under SERIALIZABLE unless `enable_shared_locking_for_serializable` is on.
- Locks are always taken in this order, so no two transactions can wait on each other in a cycle:
  order or money request (exclusive) → merchant (shared) → wallets (shared, by id) →
  ledger balances (exclusive, by ledger account id).
  Only accounts with a floor (`non_negative`) are locked. The others, such as fee revenue and a merchant's pending
  balance, take part in every payment, so each posting adds to one of 16 `ledger.balance_shards` rows instead of
  queueing for one row. Read a balance with `Ledger.balance(s)`, which adds the shards up, never from
  `ledger.balances` alone.
- Anything that must be unique is claimed with `INSERT ... ON CONFLICT DO NOTHING` (idempotency keys,
  wallets per owner and currency, ledger accounts), never with a read followed by an insert.
- Concurrency: `CORE_DB_POOL` (default 16) is how many transactions run at once. `CORE_GRPC_THREADS`
  (default 256) handler threads queue for those connections for up to `CORE_DB_POOL_TIMEOUT` seconds
  (default 4), then answer UNAVAILABLE. The Ruby gRPC server has no queue of its own, so with few
  threads it answers RESOURCE_EXHAUSTED under load and client retries crowd out real work: on 4 vCPU,
  256 load threads got 83 payments/s with 32 handler threads and 142/s with this setup.

## Running

```sh
make up migrate seed                      # from the repo root
export DATABASE_URL=postgresql://ruby_core@localhost:26257/jwallet?sslmode=disable
export $(grep -E "^(CORE_TOKEN_|JWALLET_FIELD_KEYS|WEBHOOK_SECRET_KEYS)" ../../.env.example)
bundle exec rspec                         # unit, database and concurrency specs
bundle exec packwerk check                # pack boundaries
JWALLET_ALLOW_TEST_FUNDING=1 JWALLET_ALLOW_TEST_ONBOARDING=1 JWALLET_ALLOW_TEST_VERIFICATION=1 \
  MAIL_SECRETS_KEY=local-only-not-a-secret-0123456789abcdef bin/core  # gRPC :50051
```

Buyers' and representatives' names, staff authenticator secrets and webhook signing secrets are encrypted in the database with
`JWALLET_FIELD_KEYS` and `WEBHOOK_SECRET_KEYS` (see `.env.example`; core needs both to start). After upgrading a database from
before that, or after adding a new first key, run `bin/encrypt-fields`. It also fills the hashes that support uses to search by
name. Sign-in emails are not encrypted, because accounts are looked up by them.

Core refuses to start without `CORE_TOKEN_EDGE_API` or `CORE_TOKEN_ORCHESTRATOR` (see `.env.example`). Every call must
carry the caller's token, and `lib/jwallet/core/caller_permissions.rb` lists what each caller may use. A new RPC
needs an entry there; `spec/caller_permissions_spec.rb` fails until it has one. Ruby callers build stubs with
`Jwallet::CoreStub.build(service, address, caller: "edge_api")`.

Specs tagged `:db` are skipped when `DATABASE_URL` is unset; CI always runs them.
