# <picture><source media="(prefers-color-scheme: dark)" srcset="../../../docs/images/icons/creditcard-dark.svg"><img src="../../../docs/images/icons/creditcard-light.svg" width="26" alt=""></picture> stripe_fake

An offline, stateful fake of the Stripe API surface jwallet uses, so tests and load tests run
repeatably without the sandbox, and fail on demand in ways the sandbox cannot. Standard library only,
on purpose: a C extension without free-threading support would switch the GIL back on.

```sh
cd python
uv run stripe-fake                       # http://127.0.0.1:12111, webhooks to http://localhost:4010/stripe/webhooks
STRIPE_API_BASE=http://127.0.0.1:12111 STRIPE_SECRET_KEY=sk_test_x STRIPE_WEBHOOK_SECRET=whsec_jwallet_fake ...
```

Flags (or env): `--port` (`STRIPE_FAKE_PORT`), `--webhook-url` (`STRIPE_FAKE_WEBHOOK_URL`, empty to turn
off), `--webhook-secret` (`STRIPE_WEBHOOK_SECRET`), `--connect-webhook-url`, `--seed` (`STRIPE_FAKE_SEED`; random by default, set it for repeatable ids), `--settlement-days`
(default 2), `--payout-days` (default 2), `--instant-payout-seconds` (`STRIPE_FAKE_INSTANT_PAYOUT_SECONDS`, default 20), `--platform-funds` (`STRIPE_FAKE_PLATFORM_FUNDS`, default 100,000.00 USD; Stripe's fees come out
of the platform's own balance, so without any the last payout would wait for funds), `--rate-limit` (requests/s; the sandbox allows 25), `--lenient`,
`--state-file` (`STRIPE_FAKE_STATE_FILE`; saved within seconds of a change and read back on start, so
payments and accounts survive a restart. Fault rules and undelivered webhooks do not. Default: memory only).

In pytest, start it in-process: `with FakeStripe(port=0, webhook_url=...) as fake:` and talk to it with
`FakeClient(fake.url)`. See `python/tests/stripe_fake/` for examples of every feature.

## Stripe API (real paths, form-encoded, Stripe-shaped JSON and errors)

| Area | Endpoints |
| --- | --- |
| PaymentIntents | create (with `confirm`), retrieve, update, confirm, capture (`amount_to_capture`), cancel, list, search (`metadata['k']:'v'`, `status:'x'`, joined by AND) |
| Charges | retrieve, list |
| Refunds | create (`payment_intent` or `charge`, partial), retrieve, list |
| Connect | accounts create/retrieve/update/list, external_accounts list, account_links, transfers (`source_transaction`, `transfer_group`), transfer reversals, payouts (with `Stripe-Account`) and cancel |
| Disputes | retrieve, list, update (evidence, `submit`), close |
| Balance | balance, balance_transactions (list with `type`, `created[...]`, `expand[]=data.source`) |
| Billing | products, prices (`lookup_keys[]`), Checkout sessions (subscriptions), subscriptions (change price with or without proration, cancel at period end), invoice items, invoices (create, finalise, pay, void), customer portal |
| Bank accounts | setup_intents (create with `confirm` and a mandate, retrieve), PaymentIntents with `us_bank_account` |
| Events | list, retrieve |

Behaviour that matters for jwallet:

- `Idempotency-Key` is honoured per `Stripe-Account`, kept 24 h of fake time. A replay returns the saved
  response with `Idempotent-Replayed: true`; the same key with other params is a 400 `idempotency_error`.
  Declines (402) are saved and replayed, validation errors are not, as in Stripe.
- Unknown parameters are rejected (`parameter_unknown`), as Stripe does. `--lenient` turns that off.
- Only `sk_test_`/`rk_test_` keys are accepted.
- Card funds are pending for `settlement_days`, then available; fees are 2.9% + 30. Transfers need
  available funds or a `source_transaction`, and the destination's `transfers` capability.
- A verified account has one bank account (`external_accounts`), and payouts go there or to a `destination` that
  must exist. `method=instant` works as Stripe documents it for USD: 0.50 to 9,999 each, ten a day per account
  (days start at midnight US Central time), only to an account whose `available_payout_methods` has `instant`.
- Uncaptured authorisations are cancelled after 7 days; an unanswered dispute is lost at `due_by`.
- Test cards are Stripe's own tokens, so a test runs the same against the sandbox:
  `pm_card_visa`, `pm_card_mastercard`, `pm_card_amex`, `pm_card_bypassPending` (available at once),
  `pm_card_createDispute`, `pm_card_refundFail`, `pm_card_threeDSecure2Required`, and declines
  `pm_card_chargeDeclined`, `...InsufficientFunds`, `...Fraudulent`, `...ExpiredCard`, `...IncorrectCvc`.
- Bank payments (`pm_usBankAccount_success` and Stripe's other tokens) are `processing` for four US business
  days, then succeed or fail; the fee is 0.8%, at most $5. The balance transaction (`payment`, pending) is made
  when the debit is submitted, and a `payment_failure_refund` undoes it when it fails. `..._dispute` succeeds
  and is taken back a day later as a dispute that is lost from the start. Two differences from Stripe: each
  customer's copy of a token has its own `fingerprint`, and the $4 fee for a returned payment is not charged.
- Dispute evidence `uncategorized_text` of `winning_evidence` / `losing_evidence` decides the outcome, as in
  the sandbox.
- A subscription renews on the fake's clock. The draft invoice is finalised and paid an hour after the period
  ends, so usage can be added first. A refused renewal (`pm_card_chargeCustomerFail` saves but never pays) is
  retried after 3, 5 and 7 days while the subscription is `past_due`, then the subscription is cancelled.
- Checkout, portal and invoice URLs open working pages that take Stripe's documented test card numbers.
- Webhooks are signed exactly like Stripe's (`Stripe-Signature: t=..,v1=..`), so
  `Stripe::Webhook.construct_event` verifies them. Connect events carry the top-level `account`. Failed
  deliveries are retried. Object timestamps use fake time; signatures use real time.

## Test controls (`/_fake`, JSON)

| Control | What it does |
| --- | --- |
| `POST /_fake/faults` `{"match": {"method", "path_prefix"}, "action", "status", "delay_ms", "count", "probability"}` | Fault on API calls. Actions: `commit_then_drop` (takes effect, connection closes with no answer), `fail_before_commit` (answers `status`: 500, 429, 409 `lock_timeout`), `drop_before_commit`, `delay`. Returns `{"id"}`. `GET` lists, `DELETE` clears, `DELETE /_fake/faults/{id}` removes one. |
| `POST /_fake/webhooks/faults` `{"drop_rate", "duplicate_rate", "delay_ms", "jitter_ms", "reorder_window"}` | Webhook faults, seeded so runs repeat. |
| `POST /_fake/webhooks/hold`, `/release` `{"order": "reverse"\|"shuffle"\|"fifo"}` | Queue events, then let them go out of order. |
| `POST /_fake/webhooks/replay` `{"event_id", "times", "delay_ms", "shuffle"}` | Redeliver an event. |
| `POST /_fake/webhooks/flush`, `GET /_fake/webhooks/deliveries`, `POST /_fake/webhooks/config` | Wait for delivery, inspect attempts, change URL or secret. |
| `POST /_fake/clock/advance` `{"days", "seconds"}` | Move fake time; settles funds, lands payouts, expires authorisations, renews subscriptions (add an hour to collect the renewal). |
| `POST /_fake/accounts/{id}/verify`, `/restrict` `{"disabled_reason", "past_due"}`; `GET /_fake/onboard/{id}` | Finish or block onboarding; sends `account.updated` and `capability.updated`. Account links point at `onboard`: a browser gets a page to review and submit, any other client finishes at once. |
| `POST /_fake/accounts/{id}/bank` `{"bank_name", "last4", "instant"}` | The owner replaces their bank account; sends `account.external_account.created` and `account.updated`. |
| `POST /_fake/accounts/{id}/instant_payouts` `{"failure_code"}` | The bank turns down every instant payout from now on, for example with `could_not_process`; `null` makes it take them again. |
| `GET /_fake/identity/{vs_id}?outcome=`; `POST /_fake/identity/{vs_id}/finish` `{"outcome"}` | Submit a Stripe Identity session: `verified` (default) passes, an error code such as `document_expired` or `selfie_face_mismatch` fails it back to `requires_input`. Sends `identity.verification_session.processing` then `.verified` or `.requires_input`. Session URLs point at the `GET`: a browser gets a page with the outcomes as buttons; any other client submits at once and is redirected to the session's `return_url`. |
| `GET`/`POST /_fake/checkout/{cs_id}`, `/_fake/portal/{bps_id}`, `/_fake/invoice/{in_id}` (and `/pdf`) | The hosted pages, for a person or a browser test. |
| `POST /_fake/checkout/{cs_id}/complete`, `POST /_fake/portal/{bps_id}/card` `{"payment_method"}` | Pay a Checkout session, or change the customer's card, without the page. |
| `POST /_fake/payment_intents/{id}/authenticate` `{"outcome": "succeed"\|"fail"}` | Complete or fail 3D Secure. |
| `POST /_fake/payment_intents/{id}/settle`, `/return` `{"code"}` | The bank answers a processing payment now. `return` also takes back one that had already succeeded. |
| `POST /_fake/charges/{id}/dispute`, `POST /_fake/disputes/{id}/resolve` `{"outcome": "won"\|"lost"}` | Open or decide a dispute. |
| `POST /_fake/payouts/{id}/fail` `{"failure_code"}` | Bank rejects a payout, before or after it was paid. |
| `POST /_fake/balance_transactions`, `POST`/`DELETE /_fake/balance_transactions/{id}` | Recon faults: add an unexpected transaction (or a test top-up), change an amount, hide one. |
| `GET /_fake/objects/{type}/{id}`, `GET /_fake/effects?idempotency_key=..&account=..` | Inspect state; how many times a keyed request took effect. |
| `POST /_fake/config`, `POST /_fake/reset`, `GET /_fake/state` | Change settings (rate limits, `search_lag_seconds` ...), clear everything, runtime facts including GIL state. |

Any call (API or control) may carry `Stripe-Fake-Now: <unix seconds>`. It then runs as if it were that
moment, so object timestamps, settlement and dispute dates land in the past, and the clock is back to
normal for the next call. `POST /_fake/clock/rest` `{"resting": true}` keeps calls without the header from
letting due work happen meanwhile, or a hold placed in June would expire before June is over. The demo world (`ruby/demo`) writes its history this way.

## Free-threaded Python

Each connection gets a thread (`ThreadingHTTPServer`). Request parsing, JSON encoding, signing and
delivery run in parallel; state changes take one lock. `GET /_fake/state` and the startup log report
whether the GIL is on. `python -m stripe_fake.bench` measures confirmed PaymentIntents per second with
clients and server in one process. On a 4-core cloud VM (2026-12-06, 4,000 requests per run):

| Client threads | 3.14t (GIL off) | 3.14 (GIL on) |
| ---: | ---: | ---: |
| 1 | 1,151 | 1,317 |
| 2 | 2,357 | 989 |
| 4 | 2,686 | 949 |
| 8 | 2,719 | 905 |
| 16 | 2,577 | 858 |

One thread is about 10% slower without the GIL; with parallel clients the free-threaded build does
about 2.8x the work, and the GIL build gets slower as threads contend for it.
