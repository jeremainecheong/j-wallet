# <picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/icons/store-dark.svg"><img src="../../docs/images/icons/store-light.svg" width="26" alt=""></picture> Sample shop

Plate & Press, a small print shop that takes payments with jwallet. It shows a whole integration in one place: create an order,
send the buyer to checkout, confirm payment from the webhook, refund.

`src/shop.ts` contains all the code that calls jwallet. The rest is the shop itself: `store.ts` (SQLite), `pages.ts` (HTML) and
`server.ts` (settings and start-up).

## Run it

You need Node 22.18 or later, jwallet running (`make stack`) and a merchant's secret key.

```sh
# A merchant that can take payments; prints its key once
docker compose -f deploy/compose/docker-compose.yml -f deploy/compose/docker-compose.apps.yml \
  exec edge-api bin/rails jwallet:merchant NAME="Plate & Press"

(cd sdks/typescript && npm ci)
cd examples/shop && npm install
JWALLET_API_KEY=sk_test_your_key HOST=0.0.0.0 \
  WEBHOOK_URL=http://host.docker.internal:4242/webhooks npm start
```

Open http://localhost:4242, buy a print, continue as a sandbox guest and pay with a test card.

`WEBHOOK_URL` is where jwallet's servers find the shop. In Docker they reach your machine as `host.docker.internal`, which is also
why the shop listens on every interface there. Leave both out when jwallet runs directly on your machine.

| Variable | Default |
| --- | --- |
| `JWALLET_API_KEY` | required |
| `JWALLET_BASE_URL` | `http://localhost:3001` |
| `PORT`, `HOST` | `4242`, `127.0.0.1` |
| `SHOP_URL` | `http://localhost:$PORT`, where the buyer's browser finds the shop |
| `WEBHOOK_URL` | `$SHOP_URL/webhooks` |
| `JWALLET_WEBHOOK_SECRET` | the shop registers its own endpoint and keeps the secret in `SHOP_DB` |
| `SHOP_DB` | `shop.db` |

## What to copy

- The price comes from the server, never from the browser.
- The shop's own order number is the idempotency key, so a retry finds the same order
  instead of making a second one.
- The return page only shows what the shop already knows. The signed webhook marks it paid.
- Each event id is saved with the change it causes, so a repeated webhook does nothing.

## What not to copy

The shop desk, where orders are refunded, has no sign-in. Run this on your own machine only.

Tests: `npm test`. They use a stub of jwallet, so no service has to be running.
