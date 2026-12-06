# web

Next.js (App Router, TypeScript, CSS Modules; no component kit) for J-Wallet's buyer checkout and
wallet, merchant dashboard and ops console. Talks only to `edge_api` (GraphQL); card details go from
the browser straight to Stripe through Stripe Elements.

```sh
npm install
npm run dev     # http://localhost:3000; /graphql is proxied to EDGE_API_URL (default http://localhost:3001)
npm test        # vitest
```

Set `NEXT_PUBLIC_STRIPE_PUBLISHABLE_KEY` (a `pk_test_` key) to take card details with Stripe Elements.
Without it, checkout offers Stripe's test PaymentMethods (`pm_card_visa`, declines), which the Stripe fake accepts.

| Route | Who | Lands in |
| --- | --- | --- |
| `/checkout/[orderId]` | Buyer | Phase 2 |
| `/wallet` | Buyer | Phase 2 |
| `/dashboard` | Merchant | Phase 4 |
| `/recon`, `/disputes`, `/disputes/[id]`, `/ledger` | Ops (read-only) | Phase 5 |

The ops pages are server components that call the read-only ops GraphQL API
([`ruby/gems/jwallet-ops`](../ruby/gems/jwallet-ops/README.md)) with `OPS_API_URL` and
`OPS_API_TOKEN`; the token never reaches the browser. `npm test` runs the formatting tests
(amounts are integer minor units, never floats).
