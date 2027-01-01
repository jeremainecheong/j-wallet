# <picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/icons/store-dark.svg"><img src="../../docs/images/icons/store-light.svg" width="26" alt=""></picture> demo

The demo data and its live activity: fourteen fictional shops and a hundred and eleven fictional customers with six months of
history, and a new purchase every few seconds while someone is viewing it. Run `make demo`, then open http://localhost:3000/demo
and enter as a buyer, a shop or the operations desk. "Start over" rebuilds it.

All data is created through the real code paths. Every payment, refund, dispute, top-up, transfer and payout goes through core's
own code and the Stripe fake, so the ledger balances and reconciliation agrees with Stripe, apart from three deliberate
discrepancies for the ops console to find. The build stops if the ledger does not balance.

Some shops also sell from payment links (`Catalog::LINKS`): a fund for street trees, a class with a few places left, a box that is
sold out. Most of these buyers have no account. Fern & Field also sells over the counter at two locations (`PLACES`), with three
tills, shared tips and a manager who sees only their own location. `Rota` defines the shifts, and `Crew` clocks staff in, sells
under their PIN (1234 for everyone) and closes the tills each evening. Its online store (`Takeaway`) receives and processes orders
continuously; the pictures are in `photos/`. It also sends invoices (`Bills`): paid, late, part paid and draft invoices, and
quotes.

## How the history is generated

1. `Script` generates the list of actions and their times. It is deterministic: the same seed gives the same history.
2. `Builder` runs it day by day through core. `Timeline` records the simulated time of each database transaction and dates the
   events it publishes, and `Stripe-Fake-Now` gives the Stripe fake the simulated date. `Splits` adds money requests between Ines
   and her friends; anyone she asks during a visit answers within a minute. `Passes` creates the subscriptions shops sell and lets
   people join, pause and leave; two payments are overdue at the start.
3. `Backdate` sets every row to its simulated time. A row's timestamps are the `now()` of the transaction that wrote it, so the
   time is looked up exactly, not estimated.
4. `ComingBack` has core calculate Fern & Field's customers, then writes their consents, the shop's messages and the results.
   `Habits` decides which customers lapse and which return.
5. `Watch` runs the finished history through the fraud checks, using the state at each point in time. `Trouble` then simulates the
   fraud cases of the last days. One moves money through a chain of accounts, which only Flink detects (`python/fraud_watch`).
6. `PostRoom` adds the last days' emails to the inbox, `StatusHistory` and `HelpQuestions` write the history of the status page
   and the support inbox, and `Books` runs the reconciliation service.

`Live` then uses the same flows without `Timeline`, for as long as a page polls `/watch`.

## Safety checks

It erases and rewrites a whole database and lets anyone in, so `Guard` refuses to start unless `JWALLET_DEMO=1`, Stripe is the
offline fake, no variable holds a live key, and the database is empty or already belongs to the demo. Its port is never published:
only the web server calls it, and only in a build made with `JWALLET_DEMO=1`. It is not part of the Kubernetes manifests.

## Public deployment

[deploy/oracle](../../deploy/oracle/README.md) does all of this on a free server.

In a public deployment all visitors share the same three accounts, so set `JWALLET_SHARED_DEMO=1` on both this service and
`edge_api`. Then:

- `edge_api` allows only the writes listed in `SharedDemo` (`ruby/edge_api/app/lib/shared_demo.rb`): orders, payments, refunds,
  top-ups and transfers, up to 500.00 at a time and a limited number per visitor. Everything else is refused, new endpoints
  included. That covers sign-up and sign-in codes, so no visitor's email address is stored, and names, team, keys, webhook
  addresses, plans, cards, disputes and other visitors' sessions.
- Text from one visitor is never shown to the next: orders and refunds get fixed text, and an order cannot link to another site.
- "Start over" is not available to visitors. The demo resets at `DEMO_RESET_HOUR` and after a failed build, or when you run
  `bin/start-over` inside this container. A reset takes about four minutes, during which the demo is closed.
- Ines's wallet is topped up when it runs low.

Also needed: a database and Stripe fake of its own, the fake's `/_fake` controls and this service's port kept private, no email
provider keys (mail goes to the demo inbox), `ADDRESS_LIMIT_MULTIPLIER` left at 1, and `OPS_API_TOKEN` set on web and `edge_api`
so limits count visitors rather than the web server.

To test shared mode locally: `JWALLET_SHARED_DEMO=1 ADDRESS_LIMIT_MULTIPLIER=1 make demo`.

## Guided tour

[/demo/start](../../web/app/demo/start) opens from the Start button on the demo's first page: one payment, 500 payments at once,
tampering with the ledger, and moving the shop. The steps are listed in `web/lib/demo/path.ts`, and each is a component in
`web/components/start` that uses the same `Frame`. The first two use the services below; the tampering step runs in the visitor's
browser and the move is a recording.

## One payment across the map

[/engineering](../../web/app/engineering/page.tsx) and the first guided step send one real payment and show when each component
handled it.

1. `POST /trips` creates an order for a packet of seeds and starts a trace (`Trips`). In shared mode the limit is six per visitor,
   then one every 20 seconds, and thirty for all visitors together, then one every four seconds.
2. The web server pays the order as Ines inside that trace (`web/lib/demo/setOff.ts`). Every service propagates it, as in normal
   operation.
3. In the demo each service sends its spans to this process (`POST /v1/traces`), which replaces an OpenTelemetry collector. They
   are set to `parentbased_always_off`, so only these payments are traced, and Caddy drops trace headers that come from outside.
4. The database, the ledger log and the Stripe call do not report spans. `Trip::Marks` reads the rows they wrote. Those rows also
   show when the payment is complete, because Stripe's webhook can arrive before its API response and then posts the payment
   outside the trace.

Only names, times and a short list of numbers leave this process (`Trips::FACTS`). The page text is in `web/lib/demo/trip.ts`, and
a new component needs a position in `web/lib/demo/map.ts`. `web/lib/demo/tripRecording.json` is a recorded payment, used when none
can be sent.

`next dev` loses the trace after it reloads a changed file, and the map then shows only what the rows contain. Restart it.

A component that cannot report individual payments, such as Flink, is shown on the map with a `silent` line that explains why it
does not light up.

## Fraud demo

[/demo/thief](../../web/app/demo/thief/page.tsx) steals $240 and passes it from account to account (`Chase`). `POST /chases` opens
five new accounts and sends real transfers through core's `Wallet.transfer`, in this process: three that core's own check allows,
then, once Flink has linked them and written to `risk.findings`, a fourth that is refused. `GET /chases/ID` returns the progress.

- The shared demo only records fraud findings and does not block, because its visitors share accounts. These accounts belong to no
  visitor, so `Risk.enforcing` blocks for them alone.
- The review it leaves is closed at once to keep the operations queue short. The finding stays on `/risk/patterns` for a day.
- In shared mode the limit is four per visitor, then one every 45 seconds, and twenty for all visitors together, then one a
  minute. At most three run at once.
- When none can be run, or Flink does not answer within 12 seconds, the page plays `web/lib/demo/chaseRecording.json` and labels
  it as a recording.

## Following one sale

`POST /sales` creates an unpaid order for a vase at Fern & Field (`Follow`), and "Follow one sale" on the demo's first page sends
the visitor to its checkout as Ines. Only that visitor can pay it. `GET /sales/ID` returns whether it is paid and its payment
number, so that the guide on the page (`web/lib/demo/tour.ts`) can show the same sale to the shop and to the back office. In
shared mode there are six orders at the start and another every 30 seconds.

## Burst test

[/demo/engine](../../web/app/demo/engine/page.tsx) lets a visitor send 100 to 500 payments at once and watch the result. They are
real transfers through core's `Wallet.transfer`, run in this process between twelve wallets nothing else uses (`Burst::People`),
so the total has to stay $1,200.00. Visitors can add faults (`Burst::Plan`): lost responses that are retried, all payments to one
person, and payments above the balance.

- `Burst::Watcher` sums the twelve wallets every 100 ms, each time from one snapshot. `Burst::Proof` runs five verification
  queries afterwards and the page shows their SQL.
- `Burst::Pace` limits the effect on other traffic. It reads a wallet outside the burst ten times a second: while that is fast the
  concurrency limit rises by one, and when it is slow the limit is halved. The burst's connections also run at the database's
  lowest priority.
- `Bursts` allows one at a time. In shared mode the limit is four per visitor, then one a minute, and twenty for all visitors
  together, then one every two and a half minutes, which limits how many ledger lines are added per day.
- Each burst ends with one `canonical-burst-line` in the log.

Results from other machines are on [/engineering](../../web/app/engineering/page.tsx). To add one, put a row in
`web/lib/demo/measured.ts` with the machine and the command: it then appears at the end of the page. For a separate article, add
an entry to `web/components/engineering/stories.ts` with its picture and the source of the idea.

## Settings

| Variable | |
| --- | --- |
| `DEMO_DAYS` | Days of history, 180 |
| `DEMO_SCALE` | Sales volume, 0.6. The build time is roughly proportional to the number of payments |
| `DEMO_UTC_OFFSET` | The audience's time zone, as `date +%z` prints it, so that shops are busy during its daytime and reports use it |
| `JWALLET_SHARED_DEMO`, `DEMO_RESET_HOUR` | See "Public deployment"; the hour is 4, in the audience's time zone |
| `DEMO_BURST_AT_ONCE` | How many payments of a burst may run at once, 8 |
| `DATABASE_URL`, `ADMIN_DATABASE_URL` | Core's role, and root for setting dates and resetting |
| `STRIPE_API_BASE`, `TEMPORAL_ADDRESS`, `DEMO_HOOKS_URL`, `DEMO_STRIPE_WEBHOOK_URL` | Addresses of the other services |

One webhook endpoint of Northside Books fails occasionally on purpose, so its page has retries to show.

## Tests

`bundle exec rspec` needs no services.
