# edge_api

Rails (API mode) front door, generated in phase 2 with `rails new edge_api --api --skip-active-record`.

- `app/controllers/v1/`: merchant REST Orders API (orders, captures, refunds), documented in `openapi/orders.v1.yaml`.
- `app/graphql/`: buyer checkout schema (`graphql-ruby`).
- `app/middleware/`: `Idempotency-Key` handling, API versioning, Redis rate limits.

It calls `core` over gRPC and never writes money tables.

## Buyer GraphQL (`POST /graphql`)

`JwalletSchema` in `app/graphql/` serves the buyer checkout: `viewer`, `checkout(orderId)` (the order plus
funding options) and the mutations `approveOrder` and `demoSignIn`. `schema.graphql` is the committed SDL the
web client is written against; a spec fails when it drifts.

- Buyers send `Authorization: Bearer <token>`. Tokens are signed and expire after 12 hours (`BuyerToken`).
  Sandbox only: `demoSignIn` issues one without a password when `JWALLET_ALLOW_DEMO_SIGNIN=1`.
- `approveOrder` with `WALLET` calls core's `PayWithWallet` with idempotency actor `buyer:<id>` and the
  client's key, so a retry never pays twice. Expected refusals (`INSUFFICIENT_FUNDS`, `NOT_PAYABLE`,
  `RETRY`, ...) come back in `errors`; `CARD` returns `UNSUPPORTED` until the Stripe payment workflow lands.
- Order ids are random UUIDs the merchant hands the buyer, so a signed-in buyer with the id can see the order.
