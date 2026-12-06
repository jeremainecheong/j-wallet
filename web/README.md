# web

Next.js (App Router, TypeScript, CSS Modules; no component kit) for J-Wallet's buyer checkout and
wallet, merchant dashboard and ops console. Talks only to `edge_api` (GraphQL); card details go from
the browser straight to Stripe through Stripe Elements.

```sh
npm install
npm run dev     # http://localhost:3000; /graphql is proxied to EDGE_API_URL (default http://localhost:3001)
npm test        # vitest
```

| Route | Who | Lands in |
| --- | --- | --- |
| `/checkout/[orderId]` | Buyer | Phase 2 |
| `/wallet` | Buyer | Phase 2 |
| `/dashboard` | Merchant | Phase 4 |
| `/recon`, `/disputes` | Ops | Phase 5 |
