# Architecture

J-Wallet follows the domain boundaries of a full payments platform: identity, onboarding and
capabilities, wallet, orders and checkout, payment execution, a double-entry ledger, merchant funds
(holds, reserves, payouts), refunds and disputes, and reconciliation against Stripe's records.

## Diagrams

Mermaid sources in [`diagrams/`](diagrams/) render on GitHub:

- [`1-architecture.mmd`](diagrams/1-architecture.mmd): services, boundaries and numbered data flows
- [`2-checkout.mmd`](diagrams/2-checkout.mmd): the card checkout sequence
- [`3-money-schema.mmd`](diagrams/3-money-schema.mmd): money core tables
- [`4-integration-schema.mmd`](diagrams/4-integration-schema.mmd): idempotency, outbox, Stripe events, recon

## Guarantees and where each is enforced

| Guarantee | Mechanism |
| --- | --- |
| One logical request runs once | `integration.idempotency_requests`, unique on (actor, operation, key) with an input fingerprint, written in the same transaction as the effect. Sends, payments, top-ups and refunds that were refused stay refused under that key, so a late copy cannot go through after the person was told no (`Idempotency.settle`) |
| Two requests cannot spend the same money | Balance rows locked `FOR UPDATE` in ledger-account-id order, funds re-checked inside the transaction, whole transaction retried on `40001` |
| Books always balance | Append-only postings (UPDATE and DELETE revoked from `ruby_core`), zero-sum check per journal at commit and in the integrity job |
| Committed changes reach consumers | Transactional outbox published by CockroachDB changefeeds |
| One Stripe object per logical operation | Durable id committed before calling Stripe; Stripe idempotency key derived from it; lookup by metadata after key expiry |
| Work never stays stuck | Every money workflow can be started again at any time and resumes from what core and Stripe say; `recovery-sweep` starts one for any unfinished row that has none ([0010](0010-resumable-workflows-and-one-recovery-sweep.md)) |
| An email is sent once | `integration.emails`, one row per key, written with the change it is about; retried after an unknown outcome only while the provider still recognises its key |
| Unknown outcomes are never guessed | `UNKNOWN` attempt state resolved by reading Stripe, waiting for the webhook, or reconciliation |
| Webhooks applied once | Stored once by Stripe event id; effects keyed by resource and allowed state transitions |
| No Stripe event is missed | Stored events are re-dispatched until applied, with backoff; events Stripe could not deliver are fetched from its event list every 15 minutes |

## Decisions

| ADR | Decision |
| --- | --- |
| [0001](0001-ruby-core-python-edges.md) | Ruby core and money services; free-threaded Python for read-and-compute |
| [0002](0002-outbox-via-changefeeds.md) | Outbox published to Kafka by CockroachDB changefeeds |
| [0003](0003-python-is-read-only-for-money.md) | Python services cannot move money, and must keep the GIL off |
| [0004](0004-ruby-to-python-job-handoff.md) | Ruby workflows hand jobs to Python through `recon.runs` and `SKIP LOCKED` |
| [0005](0005-temporal-own-postgres.md) | Temporal keeps its own Postgres |
| [0006](0006-stripe-connect-funds-flow.md) | Stripe Connect separate charges and transfers, manual payouts |
| [0007](0007-sequel-for-ruby-data-access.md) | Sequel for Ruby data access, with whole-transaction retries |
| [0008](0008-stripe-billing-for-plans.md) | Stripe Billing charges for plans, J-Wallet decides what a plan means |
| [0009](0009-self-hosted-observability.md) | Self-hosted observability, and money is watched from the database |
| [0010](0010-resumable-workflows-and-one-recovery-sweep.md) | Every money workflow resumes, and one sweep restarts the lost ones |
| [0011](0011-bank-top-ups.md) | Part of a bank top-up is usable before it arrives, and a returned one is owed |
| [0012](0012-rewards-are-ledger-money.md) | Rewards are money the shop has set aside, not points |
| [0013](0013-customers-are-asked.md) | A shop sees who a customer is, and writes to them, once they agree |
| [0014](0014-subscriptions-are-ordinary-orders.md) | A subscription is a calendar that makes ordinary orders |
| [0015](0015-savings-pots.md) | A savings pot is an account of its own, not a note on the balance |
| [0016](0016-fraud-checks.md) | Every payment is checked for fraud before money moves, and people decide the doubtful ones |
| [0017](0017-planned-payments.md) | A planned payment pays each date once, and is never late |
| [0017](0017-prepaid-money-is-owed.md) | Prepaid money is owed until it is spent |
| [0018](0018-prepaid-deals.md) | A deal is an order that sells money to spend at one shop |
| [0019](0019-a-gift-card-is-its-code.md) | A gift card belongs to whoever has its code, until somebody saves it |

[Security](security.md): who may do what, where that is decided, and the known limits.

## Build phases

| Phase | Delivers |
| --- | --- |
| 0. Skeleton | Layout, Compose stack, migrations and roles, changefeeds, CI, service shells |
| 1. Ledger core | Wallets, journals and postings, idempotency, P2P transfer, balance-funded purchase, ledger integrity job |
| 2. Orders and checkout | REST Orders API, GraphQL checkout, funding plans, merchant webhooks |
| 3. Stripe payments | Stripe bridge, payment workflow, card capture, top-ups, split funding, Stripe fake |
| 4. Merchants and money out | Connect onboarding, capabilities, funds release, reserves, payouts, refunds |
| 5. Disputes and reconciliation | Dispute workflow, Stripe reconciliation, exceptions queue, ops console |
| 6. Kubernetes and AWS | kind and k3s manifests, chaos tests, load tests |
