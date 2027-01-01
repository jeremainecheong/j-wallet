# <picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/icons/browser-dark.svg"><img src="../docs/images/icons/browser-light.svg" width="26" alt=""></picture> web

Every screen of jwallet: the customer's wallet and checkout, the till, the shop's dashboard, the operations console and the
developer documentation. Next.js (App Router, TypeScript), with one design for all of it: Tailwind CSS v4, shadcn/ui
components written into `components/ui`, our own icons (`components/icons.tsx`), Jwallet Display for
headlines and amounts, Hanken Grotesk for text, and light and dark themes.
Read the [design notes](DESIGN.md) before changing a screen.

## Run it

```sh
npm install
npm run dev     # http://localhost:3000; edge_api at EDGE_API_URL (default http://localhost:3001); needs OPS_API_TOKEN
npm test        # vitest
```

`PUBLIC_API_URL` is the merchant API's address as shops' own servers reach it (default `http://localhost:3001`). The
Website page shows it to shops that install the WooCommerce plugin.

Set `NEXT_PUBLIC_STRIPE_PUBLISHABLE_KEY` (a `pk_test_` key) to take card details with Stripe Elements. Without it, the card form
takes Stripe's test card numbers only and matches them to test PaymentMethods in the browser, jwallet shows the bank's approval
step itself (`components/buyer/BankStep.tsx`, answered through the Stripe fake at `STRIPE_API_BASE`, default
`http://localhost:12111`), and Stripe.js is never loaded.

### Browser tests

`e2e/` tests the critical customer journeys, on a phone and on a desktop, against a running demo:

```sh
make demo                      # once, from the repo root
npx playwright install chromium
npm run test:e2e               # about a minute; E2E_BASE_URL points it at another address
```

A new shop signs up, is paid and refunds; a new buyer adds money and sends some; support follows a dispute's
money; and every page is opened in light, dark and at 320 px. `expectUsable` in `e2e/support.ts` fails a page with an
accessibility problem (WCAG 2.2 AA), without exactly one main heading, or that scrolls sideways, and `expectReachable` one
where something lies over a link, a button or a field. A new page belongs in the list in `e2e/pages.spec.ts`.

## Pages

| Route | Who | Talks to |
| --- | --- | --- |
| `/checkout/[orderId]` | Buyer | GraphQL (`approveOrder` with WALLET, CARD or SPLIT, `paymentAttempt`) |
| `/wallet` | Buyer | GraphQL (`viewer.wallet`, `addTestFunds`, `topUpWallet` + `topup`, `sendMoney`; `wallet.bank`, `linkBankAccount`, `topUpFromBank`, `setAutoTopUp`) |
| `/`, `/pricing` | Anyone | nothing: prices in `lib/pricing.ts`, held to core's `plans.yml` by a test |
| `/docs`, `/docs/api/[resource]` | Developers | nothing: built from `public/openapi.json` and `lib/docs` |
| `/inbox` | Anyone, sandbox only | GraphQL (`demoInbox`, `demoEmail`; needs `JWALLET_DEMO_INBOX=1` on edge_api and core) |
| `/sign-up`, `/sign-in`, `/welcome`, `/invite/[token]` | Business teams | `/app` endpoints from the server |
| `/dashboard` (orders, onboarding banner), `/dashboard/orders/[id]`, `/dashboard/payouts(/[id])`, `/dashboard/disputes(/[id])`, `/dashboard/webhooks` | Merchant | REST `/v1` from the server |
| `/dashboard/rewards` | Merchant | `/app/organisations/:id/rewards` from the server |
| `/dashboard/discounts` | Merchant | `/app/organisations/:id/discounts` from the server |
| `/dashboard/deals` | Merchant | `/app/organisations/:id/deals` from the server |
| `/dashboard/gift-cards` | Merchant | `/app/organisations/:id/gift_cards` from the server |
| `/gift/[code](/poster)` | Anyone buying a gift card | GraphQL (`giftShop`, `buyGiftCard`, then checkout and `boughtGiftCard`) |
| `/g/[code]` | The recipient of a gift card. Anyone with the address can use the card | GraphQL (`giftCard`, `claimGiftCard`) |
| `/dashboard/team(/history)`, `/dashboard/api-keys`, `/dashboard/settings` | Merchant | `/app` endpoints from the server |
| `/till`, `/till/sales(/[id])`, `/till/day(/closings)`, `/till/close`, `/till/items`, `/till/staff(/hours)` | Shop staff. A cashier sells; a manager also has daily totals and staff | `/till` endpoints from the server; the screen asks `/till/api/*` here, which adds the session |
| `/photos/[id]` | Anyone | edge_api `/photos/:id`, passed on with a year of caching: a photo never changes |
| `/t/[code]` | A customer at the counter, signed in or not | GraphQL (`tillSale`, `tillSaleReward`, `openTillOrder`, then as checkout) |
| `/s/[slug](/checkout)`, `/o/[code]` | A customer ordering ahead, signed in or not | GraphQL (`store`, `placeStoreOrder`, `storeOrder`, `cancelStoreOrder`) |
| `/s/[slug]/poster` | The shop, to print | GraphQL (`store`) |
| `/till/orders`, `/dashboard/store` | Shop staff: orders to make; a manager sets the store up | REST (`/till/orders`, `/till/store`) |
| `/recon`, `/disputes`, `/disputes/[id]`, `/ledger` | Ops (read-only) | ops GraphQL from the server |

The buyer's session is in an httpOnly, SameSite=Strict cookie. Pages call `/graphql` on this server
(`app/graphql/route.ts`), which refuses requests from other sites, adds the session and passes the call on, so
page scripts never hold the token. This server proves itself to edge_api with `OPS_API_TOKEN` (the same value on
both; without it buyers cannot sign in). `localStorage` keeps a mark that someone is signed in
and, only in the app on a home screen, the last balance; signing out clears both, and the remembered email.
Security headers, the content policy included, are in `next.config.ts`: anything loaded from another site has to
be added there.

### On a home screen

- `public/sw.js` caches the empty `/wallet` page, the build's own files and `/offline.html`, so the app opens immediately and
  offline. It never caches a response from `/graphql` or any page with personal data. It runs in production builds only.
- `lib/app/lastBalance.ts` stores the balance shown while the current one loads. It is not stored in a browser tab.
- `lib/graphql.ts` refuses to send a change while the phone is offline. Use `useWalletMove` or `useIdempotencyKey` for anything
  that moves money: they distinguish "nothing was sent" from "the outcome is unknown".
- `lib/scan.ts` lists the codes the scanner opens: our own `/t/<till>`, `/s/<shop>`, `/o/<order>`, `/pay/<code>`, `/gift/<code>`, `/g/<gift card>`, `/checkout/<id>` and `/requests/<id>` links on
  this site, nothing else. A new kind of QR code belongs in that list. Scanning opens a page and never pays.
- With a passkey (`lib/passkeys.ts`) the wallet locks after five minutes without a request. edge_api refuses with `LOCKED`,
  `graphql()` holds the request, `components/app/LockScreen` asks for the passkey, and the same request is sent again. Passkeys
  belong to the address in `WEB_BASE_URL` (core), so open the app there: `http://localhost:3000`, not `127.0.0.1`.
- Notifications (`lib/app/push.ts`) are turned on per device, under Account or the shop's Settings. `public/sw.js` shows them; it
  must show something for every push, or the browser revokes the permission. Signing out turns them off before the session ends,
  and signing in as another user turns off the previous user's. An iPhone offers them only from the home screen (iOS 16.4 and
  later).
- Shops install their dashboard as a separate app (`public/shop.webmanifest`).

Buyers sign in with their email and a six-digit code (`startSignIn` / `verifySignIn`). The email with it
opens at `/inbox`; with `JWALLET_SHOW_SIGN_IN_CODES=1` on edge_api and core the page also shows the code with a "Fill in" button. The last
address used on the device is filled in next time. "Try it as a sandbox guest" uses `demoSignIn` (edge_api
needs `JWALLET_ALLOW_DEMO_SIGNIN=1`). Adding test funds needs core started with `JWALLET_ALLOW_TEST_FUNDING=1`.

Merchants sign up and sign in at `/sign-up` and `/sign-in` with their work email and a six-digit code. Two
httpOnly, SameSite=Lax cookies follow: `jw_session`, the session token, and `jw_merchant`, the business that is
open (`lib/team/session.ts`). Only this server reads them. `currentTeam()` in `lib/team/api.ts` gives a page the
person, their business and role, or sends them to sign in; `merchantApi()` calls `/v1` for the open business and
`teamApi()` calls `/app`. The API checks the role on every change; `<Can permission>` only hides buttons that
would be refused. Businesses made with `rails jwallet:merchant` have an API key but no team, so they do not
appear in the dashboard. Every money-moving request
carries an Idempotency-Key that is reused when the outcome was unknown, so retrying never charges,
captures or refunds twice. Forms ask through `lib/reach` (`useAction`, `useToastAction`, `sendForm`): without an answer
the form stays as it was typed and says what is known. `experimental.useOffline` lets pages wait for a lost
connection; Next would also send a form again by itself then, which `lib/sentOnce` prevents. Behind plain HTTP in
production, set `COOKIES_INSECURE=1`.

The ops pages are server components that call the read-only ops GraphQL API
([`ruby/gems/jwallet-ops`](../ruby/gems/jwallet-ops/README.md)) with `OPS_API_URL` and
`OPS_API_TOKEN`; the token never reaches the browser. That token only proves the call comes from this
server. Staff sign in at `/ops/sign-in` with an email, password and authenticator code, and every page
needs their session (httpOnly, SameSite=Strict cookie; 8 hours, or 30 minutes idle). What they open is
recorded in the audit log at `/audit`, which only the ADMIN role can read. Create the first operator with
`bin/operator create` in `ruby/core`; it prints the password and the authenticator link once. Set
`WEB_PROXY_HOPS` to the number of trusted proxies in front of the web server so the recorded address
is the real one.
