# <picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/icons/creditcard-dark.svg"><img src="../../docs/images/icons/creditcard-light.svg" width="26" alt=""></picture> stripe_bridge

The only code that calls Stripe, plus the webhook receiver. Stripe runs in sandbox (test) mode only; the
client refuses live keys. This file is the contract other services build on.

| Process | Command |
| --- | --- |
| Stripe activity worker (task queue `stripe`) | `bin/worker` |
| Webhook receiver (`POST /stripe/webhooks`, `GET /healthz`) | `bundle exec puma config.ru -p 4010` |
| Sweeper: re-dispatches events not applied yet, fetches events Stripe never delivered | `bin/sweeper` |

Environment: `STRIPE_SECRET_KEY` (sk_test_...), `STRIPE_WEBHOOK_SECRET`, `STRIPE_API_BASE` (optional, for the
Stripe fake), `TEMPORAL_ADDRESS`, `DATABASE_URL`, `STRIPE_MAX_RPS` (default 20; the sandbox allows 25). For the
sweeper: `STRIPE_EVENT_BACKFILL_EVERY_SECONDS` (default 900) and `STRIPE_EVENT_BACKFILL_GRACE_SECONDS` (default 300,
how long a webhook gets to arrive by itself).

## Stripe activities (ruby/stripe_bridge, Temporal task queue `stripe`)

The only code that calls Stripe. Each returns the raw PaymentIntent as a Hash (`pi.to_hash`, string keys).

| Activity name | Input (Hash, string keys) | Stripe Idempotency-Key |
| --- | --- | --- |
| `StripeCreatePaymentIntent` | attempt_id, order_id, amount_minor, currency, capture_method (automatic or manual), stripe_payment_method_id, stripe_customer_id (opt), return_url (opt) | `<attempt_id>:create` |
| `StripeRetrievePaymentIntent` | payment_intent_id | none (read) |
| `StripeFindPaymentIntent` | attempt_id; returns the PI or nil (search `metadata['jwallet_attempt_id']`) | none (read) |
| `StripeCapturePaymentIntent` | attempt_id, payment_intent_id, amount_minor (opt) | `<attempt_id>:capture` |
| `StripeCancelPaymentIntent` | attempt_id, payment_intent_id, reason (opt) | `<attempt_id>:cancel` |

- Create always uses `confirm: true` and metadata `{jwallet_attempt_id, jwallet_order_id}`.
- A card decline is NOT an error: Stripe's 402 carries the PaymentIntent (status `requires_payment_method`,
  `last_payment_error` set) and the activity returns it.
- Retryable (Temporal retries with the same key): network errors, 429, 5xx, `lock_timeout`.
- Non-retryable ApplicationError types: `StripeInvalidRequest`, `StripeAuthentication`, `StripePermission`,
  `StripeIdempotencyMismatch`.
- Adding activities (Connect, refunds, payouts, disputes, recon): subclass
  `Jwallet::StripeBridge::Activities::Base`, call `stripe_call(idempotency_key:) { |client, opts| ... }`,
  register the class in `Jwallet::StripeBridge::Activities::ALL`. Name activities `Stripe<Verb><Object>`.
- `STRIPE_API_BASE` overrides the Stripe host (for the Python Stripe fake). Keys: `STRIPE_SECRET_KEY`,
  `STRIPE_WEBHOOK_SECRET`.

## PaymentWorkflow (ruby/orchestrator, task queue `jwallet-core`)

- Workflow type `PaymentWorkflow`, id `card-payment-<attempt_id>`.
- Input: attempt_id, order_id, amount_minor, currency, capture_method, stripe_payment_method_id,
  stripe_customer_id (opt), created_at (when core committed the attempt; without it the workflow asks core),
  payment_intent_id (if core knows it).
- Signals: `stripe_event` {stripe_event_id, type}, `capture` {}, `cancel` {reason}.
- Query: `state` returns {status, payment_intent_id, ...}.
- Core activities it calls (gRPC to core's CardPaymentsService, `CORE_GRPC_ADDRESS`): `CoreApplyPaymentIntent`
  {attempt_id, payment_intent, source}, `CoreMarkOutcomeUnknown` {attempt_id, reason}, `CoreFailCardPayment`
  {attempt_id, code, message}, `CoreApplyStripeEvent` {stripe_event_id}. Each returns the attempt
  {attempt_id, status, payment_intent_id}; the workflow branches on core's status, never its own guess.
- Unknown outcomes: a create that times out is marked UNKNOWN, then replayed with the same idempotency key
  (inside 23 hours of the attempt's creation) or found by metadata search (after), backing off up to an hour for as
  long as it takes. If Stripe still has no record two hours after that window, the attempt ends FAILED (`not_sent`).
  It may be started again at any time for an attempt that has not ended. Waiting states poll Stripe (every 15 minutes for 3D Secure, every 6 hours for an
  authorization) in case a webhook is lost; 3D Secure is canceled after 24 hours and authorizations after 6 days.


## Adding Stripe calls (all siblings)

- Base class: `Jwallet::StripeBridge::Activities::Base` in `ruby/stripe_bridge/lib/jwallet/stripe_bridge/activities/base.rb`.
  In `execute`, call `stripe_call(idempotency_key: "...", stripe_account: nil) { |client, opts| client.v1.<resource>.create(params, opts) }`.
  It returns the Stripe object; return `obj.to_hash` (or a normalised Hash) from the activity.
- Client: `Jwallet::StripeBridge.client` builds `Stripe::StripeClient.new(STRIPE_SECRET_KEY, api_base: STRIPE_API_BASE)` with
  `max_network_retries: 0`, because Temporal owns retries. Tests inject a client or point STRIPE_API_BASE at the fake.
- Errors become `Temporalio::Error::ApplicationError`:
  - retryable, type `StripeTransient`: connection errors, 429, 5xx, `lock_timeout`;
  - non-retryable: `StripeInvalidRequest`, `StripeIdempotencyMismatch`, `StripeAuthentication`, `StripePermission`,
    `StripeCardError` (details[0] is Stripe's error JSON).
- Register new activity classes in `Jwallet::StripeBridge::Activities::ALL` (one line each, in `activities.rb`).
  The bridge worker (`ruby/stripe_bridge/bin/worker`) polls task queue `stripe` with all of them.

## Routing stored webhook events (all siblings)

Every verified event is stored once, then the receiver starts workflow `StripeEventWorkflow` with id
`stripe-event-<evt_id>` on `jwallet-core` (id reuse: allow only after failure, so a stored event runs once;
the sweeper restarts events whose `applied_at` is still NULL, waiting longer after each try, up to 6 hours). Input: {stripe_event_id, type, object_id,
account (Connect acct id or nil), object (event.data.object as a Hash)}.

The workflow picks the handler by event-type prefix from `Jwallet::Orchestrator::StripeEvents::ROUTES`
(`ruby/orchestrator/lib/jwallet/orchestrator/stripe_events.rb`), e.g. `"payment_intent." => StripeEvents::PaymentIntent`.
A handler is a module with `self.call(event)` that runs inside the workflow: it may execute activities and signal
other workflows (`Temporalio::Workflow.external_workflow_handle(id).signal(...)`). It must be idempotent.
After the handler returns, the workflow sets `applied_at`. Events with no route are just marked applied.
To add yours: add a handler file under `ruby/orchestrator/lib/jwallet/orchestrator/stripe_events/` and one line in ROUTES.

Default route: when no prefix matches and the object has `metadata.jwallet_workflow_id`, the workflow signals
that workflow with signal `stripe_event` and {stripe_event_id, type, object_id, account, object}. A missing or
closed target workflow is ignored. Use signal name `stripe_event` everywhere for Stripe evidence.

## Saved-card activities (buyers' Stripe Customers)

| Activity name | Input | Stripe Idempotency-Key |
| --- | --- | --- |
| `StripeCreateCustomer` | buyer_id, email, customer_idempotency_key | `jwallet-buyer-customer-<buyer_id>` (from core) |
| `StripeAttachPaymentMethod` | payment_method_id, customer_id, idempotency_key; returns payment_method_id, brand, last4, exp_month, exp_year | `jwallet-save-card-<buyer>-<key>` |
| `StripeDetachPaymentMethod` | payment_method_id; already detached counts as done | none |

Used by the orchestrator's `SaveCard` and `RemoveCard` workflows. A test token such as `pm_card_visa` becomes a
new PaymentMethod when attached, as in Stripe's sandbox; the Stripe fake does the same and refuses a saved card
paid without its Customer.
