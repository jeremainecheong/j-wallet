# <picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/icons/lock-dark.svg"><img src="../../docs/images/icons/lock-light.svg" width="26" alt=""></picture> edge_api

Rails 8.1 in API mode (no Active Record): the HTTP front door. It holds no money state; every read
and change goes to `core` over gRPC (`app/lib/core_client.rb`).

| Path | Owner | Auth |
| --- | --- | --- |
| `/v1/*` merchant REST API (`app/controllers/v1/`) | this README | secret API key |
| `/app/*` team accounts for the dashboard (`app/controllers/app/`) | this README | session token |
| `POST /graphql` buyer checkout (`app/graphql/`) | buyer checkout | buyer token |
| `POST /ops/graphql` ops console (`app/graphql/ops/`) | ops console | ops |

## Billing

`/app/organisations/:id/billing` is what a business pays jwallet: its plan, usage and invoices. It is not part of the
merchant API. Everyone on the team can look; changes need `billing.manage`. The prices are in
`ruby/core/packs/billing/config/plans.yml`; give one merchant its own rates with `bin/rails jwallet:rates`.

## Merchant REST API

Described in one file, [`openapi/v1.yaml`](openapi/v1.yaml). The docs site (`web/app/(docs)`), the
[client libraries](../../sdks) and the specs all read it:

- Every `/v1` response in a request spec is validated against it, and unknown fields fail. Tag an example
  `:off_contract` only when it cannot match by design.
- `spec/openapi_spec.rb` fails when a route is missing from the file, or the file names a route that is gone.
- After changing it, run `ruby sdks/generate.rb` from the repository root and commit what it writes.

```sh
# Both terminals: how core knows who is calling
export CORE_TOKEN_EDGE_API=local-only-edge-api-caller-token
# Terminal 1: core (needs make up migrate seed)
cd ruby/core && DATABASE_URL=postgresql://ruby_core@localhost:26257/jwallet?sslmode=disable bundle exec bin/core
# Terminal 2: edge_api on :3001
cd ruby/edge_api && bin/rails server
# Create a merchant and a secret key (printed once)
bin/rails jwallet:merchant NAME="Demo Shop" FEE_BPS=290

curl localhost:3001/v1/orders -u sk_test_...: -H "Idempotency-Key: inv-1001" \
  -d amount=1500 -d currency=usd -d merchant_reference=inv-1001
curl localhost:3001/v1/orders?limit=10 -u sk_test_...:
# Pay by card (Stripe test payment method). intent=authorize orders then need capture or void.
curl localhost:3001/v1/orders/<id>/confirm -u sk_test_...: -H "Idempotency-Key: pay-1001" -d payment_method=pm_card_visa
curl localhost:3001/v1/orders/<id>/card_payment -u sk_test_...:
curl -X POST localhost:3001/v1/orders/<id>/capture -u sk_test_...: -H "Idempotency-Key: cap-1001"
# Refund (amount optional: defaults to everything not yet refunded). A split order is refunded card
# leg first, then wallet leg; a refund spanning both returns the other leg in related_refunds.
curl localhost:3001/v1/orders/<id>/refunds -u sk_test_...: -H "Idempotency-Key: ref-1001" -d amount=500
```

Card payments run in `PaymentWorkflow` (orchestrator), driven through `PaymentWorkflows`
(`app/lib/payment_workflows.rb`): core records each request first, then edge_api starts the workflow
(confirm) or signals it (capture, void) with signal-with-start, so a workflow whose start was lost is
started then. If Temporal is unreachable the merchant gets a 503 and retries with the same key.
Card refunds start `RefundWorkflow` (`app/lib/refund_workflows.rb`, id `refund-<refund_id>`) the same
way; wallet refunds complete inside core. Orchestrator's sweeper schedules restart either kind of
workflow if a start was lost.

Payment links (`/v1/payment_links`) sell without a shop: core keeps the link and its stock, and the order is made only when a
buyer presses Pay (`openPaymentLinkOrder`). Their address is `PAYMENT_LINK_BASE_URL` (default `http://localhost:3000/pay`) plus
the code. Card payments need no account: `payAsGuest` returns a signed token that lets that browser follow its own
payment and nothing else (`app/lib/guest_payment_token.rb`).

The till (`/till`, `app/controllers/till`) is for signed-in team members only and is not part of the public API. A customer's side is
GraphQL: `tillSale` and `openTillOrder`, then checkout as usual. The rules are in `ruby/core/packs/till/README.md`.
What the shop sells is one list for the till and its store (`ruby/core/packs/catalog/README.md`); its photos are public at `/photos/:id`.

The online store: customers use GraphQL (`store`, `placeStoreOrder`, then checkout as usual, `storeOrder`, `cancelStoreOrder`), with no
account needed. Staff use `/till/orders` (the queue) and `/till/store` (its settings). The rules are in `ruby/core/packs/store/README.md`.

Sales tax (`/app/organisations/:id/tax`, `app/controllers/app/tax_controller.rb`) is set in the dashboard by those with
`account.manage`. One order read by itself lists what was sold and the tax inside (`lines`, `amount_tax`, `taxes`). The rules are in
`ruby/core/packs/tax/README.md`.

Conventions (`V1::BaseController`):

- **Authentication.** `Authorization: Bearer sk_test_...`, or the key as the basic-auth username. core
  stores only a SHA-256 of each key. Lookups are cached for 60 seconds (`MerchantApiKeys`). Revoking or rolling
  a key in the dashboard clears its entry, so it stops at once when `REDIS_URL` is set; without Redis, other
  processes may accept it for up to a minute.
- **Dashboard sessions.** The dashboard calls the same endpoints with a team member's session token (`ses_...`)
  and the merchant in `JWallet-Merchant`. Reads need membership; each controller names the permission its writes
  need (`self.write_permission`), and a controller that names none is read-only for sessions. Writes always
  re-check the session with core, and are added to the organisation's history (`DashboardActions`).
- **Idempotency.** Send `Idempotency-Key` (up to 255 characters) on every POST. core claims
  `(merchant, operation, key)` in the same transaction as the effect: a retry with the same key and
  parameters returns the original result, and the same key with different parameters gets
  `400 idempotency_error`. Failed requests store nothing, so they can be retried with the same key.
  Without the header each POST gets a random key, which protects nothing.
- **Timeouts.** A `503 service_unavailable` means the outcome is unknown: retry with the same key.
- **Versioning.** `JWallet-Version: 2026-12-06` (date-named, latest by default, echoed in the
  response). A breaking change is added to `ApiVersion::CHANGES` with a `downgrade` from the new shape
  to the old one; controllers only build the latest shape.
- **Errors.** `{"error": {"type", "code", "message", "param", "request_id"}}` for every failure, including
  unknown routes and unreadable bodies (`ErrorEnvelope`). core sends a stable `error-code` trailer with each
  gRPC error, which becomes `code`.
- **Lists.** `limit` (1 to 100) and `starting_after`, answered with `data` and `has_more`. A bad or
  foreign cursor is a 400 on `starting_after` (`page_params` and `render_list`).
- **Checkout.** An order carries `checkout_url` (`CHECKOUT_BASE_URL` plus its id) and the `return_url` the
  merchant gave, which core checks.
- **Address limits.** Sign-in codes, code checks, wrong API keys and the buyer API are also limited per address
  (`app/lib/address_limits.rb`). The browser's address is believed only from our web server (`X-Web-Token`).
- **Rate limits.** `RATE_LIMIT_PER_SECOND` (default 25) per merchant, counted in Redis when
  `REDIS_URL` is set so all processes share it; `429 rate_limit_error` with `Retry-After` beyond it.

Order events (`order.created`, `order.completed`, `payment.succeeded`) are written by core to the
outbox and delivered to merchants by `webhook_dispatcher`; the order inside them has the same shape
as `GET /v1/orders/:id`.

## Team accounts (`/app`)

What the dashboard needs beyond the merchant API: sign-in with an emailed code, organisations, members, invites,
API keys and history. Controllers inherit `App::BaseController` and pass the signed-in user to core's
`AccountsService`, which checks roles ([`packs/accounts`](../core/packs/accounts/README.md)). A controller whose core
call does not check roles calls `require_permission!("billing.manage")` first.

| Route | Does |
| --- | --- |
| `POST /app/sign_in`, `POST /app/sign_in/verify` | Send a code; trade it for a session token |
| `GET /app/profile`, `PATCH /app/profile` | The user, their organisations and open invites; change their name |
| `GET /app/sessions`, `DELETE /app/sessions/:id` or `/all`, `DELETE /app/session` | Signed-in devices |
| `POST /app/organisations`, `PATCH /app/organisations/:id` | Create (with test and live merchants), rename |
| `GET .../team`, `PATCH` and `DELETE .../members/:id` | Members and open invites; change a role; remove or leave |
| `POST .../invites`, `DELETE .../invites/:id` | Invite or invite again; withdraw |
| `POST /app/invites/preview`, `POST /app/invites/:id/accept` | What a link is for; join |
| `.../api_keys` (`GET`, `POST`, `DELETE /:id`, `POST /:id/roll`) | Keys of the merchant in `merchant_id` |
| `.../rewards` (`GET`, `PUT`, `DELETE`) | The shop's rewards and how they do; start or change; stop (`account.manage`) |
| `.../customers`, `.../customers/:id` | Who buys, in groups; one customer's visits. Names, emails and notes need `customers.manage` |
| `POST`, `DELETE .../customers/:id/notes` | Notes for the team (`customers.manage`) |
| `PUT .../customers/lapsed_days` | After how long without a visit a customer has lapsed (`account.manage`) |
| `.../customer_messages` (`GET`, `POST`) | What was sent and what followed; write to a group (`account.manage`) or one customer (`customers.manage`) |
| `PUT`, `DELETE .../customer_messages/automatic/:moment` | The message for `lapsed` customers, or after `visits` (`account.manage`) |
| `.../discounts` (`GET`, `POST`), `.../discounts/:id/stop` | Discount codes and what they brought in; start one; stop one (`account.manage`) |
| `.../deals` (`GET`, `POST`), `.../deals/:id/stop` | Prepaid deals and what customers still have to spend; put one on sale; stop one (`account.manage`) |
| `.../gift_cards` (`GET`, `PUT`) | Whether the shop sells gift cards, its page, what it sold and what is still on them; start or stop selling (`account.manage`) |
| `GET .../audit_events` | Who did what |

`...` is `/app/organisations/:organisation_id`. With `JWALLET_SHOW_SIGN_IN_CODES=1` (sandbox) responses include the
code (`dev_code`) and invite token (`dev_token`).

## Tests

`spec/requests/tenant_isolation_spec.rb` calls every `/v1` route for another merchant's data. New routes are covered
as soon as they are added.

`bundle exec rspec`. Request specs replace core with doubles, so they need no database. The
end-to-end path is covered by core's specs plus a manual run as above.

## Buyer GraphQL (`POST /graphql`)

`JwalletSchema` in `app/graphql/` serves the buyer checkout: `viewer`, `checkout(orderId)` (the order plus
funding options) and the mutations `approveOrder` and `demoSignIn`. `schema.graphql` is the committed SDL the
web client is written against; a spec fails when it drifts.

- Buyers send `Authorization: Bearer <token>`. Tokens are signed and expire after 12 hours (`BuyerToken`).
  Buyers sign in with email and a one-time code: `startSignIn(email)` then `verifySignIn(signInId, code)`
  returns the token (the first sign-in creates the account; core's `BuyersService` keeps codes hashed, 10
  minutes, 5 guesses, one use, 5 codes per address per 15 minutes). Core queues the email that carries the code (`ruby/mailer`); with
  `JWALLET_SHOW_SIGN_IN_CODES=1` (sandbox) `startSignIn` also returns it in `devCode`.
  Sandbox only: `demoSignIn` issues one without a password when `JWALLET_ALLOW_DEMO_SIGNIN=1`.
- Emails: `Buyer.emailPreferences` and `setEmailPreference(category, enabled)` for the optional ones. With
  `JWALLET_DEMO_INBOX=1` (sandbox), `demoInbox(to)` and `demoEmail(id)` show every email sent, codes included.
- Saved cards: `Buyer.paymentMethods` (default first), `savePaymentMethod(stripePaymentMethodId, idempotencyKey)`,
  `setDefaultPaymentMethod(id)`, `removePaymentMethod(id)`. Saving starts the orchestrator's `SaveCard` workflow
  (`save-card-<buyer>-<key>`: Stripe Customer created once per buyer, card attached, recorded in core's
  `BuyersService`) and waits up to 20 s; a refused card is `CARD_DECLINED`. `approveOrder` and `topUpWallet`
  take `savedPaymentMethodId` instead of a PaymentMethod; only the buyer's own cards resolve, and the
  PaymentIntent carries the buyer's Customer. Removing a card starts `RemoveCard` to detach it in Stripe.
- Wallet statement: `Wallet.activity(first, after)` pages core's `WalletService.ListActivity`, which reads the
  wallet's ledger postings newest first (funding, top-ups, transfers, order payments and holds, releases, refunds)
  with the order, merchant or other buyer behind each, merged with the owner's card purchases (`CARD_PAYMENT`, with
  the saved card's brand and last four; `approveOrder` passes `buyer_id` so core records who paid). `nextCursor`
  is opaque.
- Rewards: `orderReward(orderId)` (no sign-in needed) says what the shop gives back and what this buyer can use now;
  `approveOrder(rewardMinor)` uses exactly that much or answers `REWARD_CHANGED`; `Buyer.rewards` lists where they stand.
- Shops a buyer shares with: `shopConsent(orderId)` says whether to ask, `setShopConsent` records the answer, `Buyer.shops` lists them.
  `answerShopMessages(code)` is the stop link in a shop's message and works without signing in.
- Discount codes: `applyCode(orderId, code)` and `removeCode(orderId)` change an open order's amount (no sign-in needed,
  except for codes that work once per customer). Paying with `expectedMinor` answers `PRICE_CHANGED` instead of charging another amount.
- `orderPreview(orderId)` needs no sign-in: the checkout link shows the amount, status and merchant name
  (`Order.merchantName`, filled by `GetOrder`) before the buyer signs in. Nothing about any buyer is exposed.
- `approveOrder` with `WALLET` calls core's `PayWithWallet` with idempotency actor `buyer:<id>` and the
  client's key, so a retry never pays twice. Expected refusals (`INSUFFICIENT_FUNDS`, `NOT_PAYABLE`,
  `RETRY`, ...) come back in `errors`.
- `approveOrder` with `CARD` and a `stripePaymentMethodId` calls core's `StartCardPayment` (the order becomes
  `APPROVED`) and starts `PaymentWorkflow` (`card-payment-<attempt_id>`, queue `jwallet-core`, `TEMPORAL_ADDRESS`).
  It returns the `paymentAttempt`; clients poll `paymentAttempt(id)` and finish 3-D Secure with `clientSecret`.
  If Temporal is unreachable the buyer gets `RETRY`; the same key returns the same attempt and starts its workflow.
- Order ids are random UUIDs the merchant hands the buyer, so a signed-in buyer with the id can see the order.

## Ops GraphQL (`POST /ops/graphql`)

`/ops/graphql` serves the read-only ops console API from [`../gems/jwallet-ops`](../gems/jwallet-ops/README.md), with its own token (`OPS_API_TOKEN`) and SELECT-only database role (`OPS_DATABASE_URL`).
