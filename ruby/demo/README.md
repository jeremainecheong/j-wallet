# <picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/icons/store-dark.svg"><img src="../../docs/images/icons/store-light.svg" width="26" alt=""></picture> demo

The demo world: fourteen invented shops and a hundred and eleven invented customers with six months behind them, and a new purchase
every few seconds while someone is looking. `make demo`, then open http://localhost:3000/demo and walk in as a buyer, a shop
or the operations desk. "Start over" builds it afresh.

Nothing is faked on the way in. Every payment, refund, dispute, top-up, transfer and payout goes through core's own code and
the Stripe fake, so the ledger balances and reconciliation agrees with Stripe, apart from three strays planted for the ops
console to find. The build stops if the books do not balance.

Some shops also sell from payment links (`Catalog::LINKS`): a fund for street trees, a class with a few places left, a box that sold out.
Most of the people who pay them have no account. Fern & Field also sells over the counter at two locations (`PLACES`), with
three tills, shared tips and a manager who sees only their own location. `Rota` says who works when, and `Crew` clocks them in,
sells under their PIN (everyone's is 1234) and closes the tills each evening. Its online
store (`Takeaway`) has orders that keep arriving and moving along; the pictures are in `photos/`.
It bills offices and parties as well (`Bills`): paid, late, part paid and draft invoices, and quotes.

## How history is written

1. `Script` decides who sets out to do what, and when. It is pure: the same seed tells the same story.
2. `Builder` plays it day by day through core. `Timeline` notes which moment of the story each database transaction stands
   for, dates the events it publishes, and `Stripe-Fake-Now` tells the Stripe fake what day it is.
   `Splits` adds what Ines and her friends ask each other for; anyone she asks while you watch answers within a minute.
   `Passes` opens what shops sell by subscription and lets people join, pause and leave; two payments are overdue when you arrive.
3. `Backdate` moves every row to its moment. A row's timestamps are the `now()` of the transaction that wrote it, so this is a
   lookup, not a guess.
4. `ComingBack` lets core work out Fern & Field's customers, then writes what they agreed to, what the shop sent and what followed.
   `Habits` decides who drifts away from the shop and who returns.
5. `Watch` puts the finished history through the fraud checks, as each moment looked at the time. `Trouble` then plays the last days' thieves. One passes money
   along from account to account, which only Flink sees (`python/fraud_watch`).
6. `PostRoom` puts the last days' emails in the inbox, `StatusHistory` and `HelpQuestions` write what the status page and
   support's inbox remember, and `Books` has the reconciliation service check everything.

`Live` then uses the same flows without `Timeline`, for as long as a page keeps asking `/watch`.

## Where it may run

It wipes and rewrites a whole database and lets anyone in, so `Guard` refuses to start unless `JWALLET_DEMO=1`, Stripe is the
offline fake, no variable holds a live key, and the database is empty or already the demo's own. Its port is never published:
the web server calls it, and only in a build made with `JWALLET_DEMO=1`. It is not part of the Kubernetes manifests.

## Putting it online

[deploy/oracle](../../deploy/oracle/README.md) does all of this on a free server.

On the internet everyone walks in as the same three people, so set `JWALLET_SHARED_DEMO=1` on both this service and `edge_api`.
Then:

- `edge_api` allows only the writes listed in `SharedDemo` (`ruby/edge_api/app/lib/shared_demo.rb`): orders, payments, refunds,
  top-ups and transfers, up to 500.00 at a time and a limited number per visitor. Everything else is refused, new endpoints
  included. That covers sign-up and sign-in codes, so no visitor's email address is stored, and names, team, keys, webhook
  addresses, plans, cards, disputes and other visitors' sessions.
- What visitors type never reaches the next one: orders and refunds get fixed words, and an order cannot link to another site.
- "Start over" is gone. The world starts over at `DEMO_RESET_HOUR` and after a failed build, or when you run
  `bin/start-over` inside this container. It takes about four minutes, during which the doors are shut.
- Ines's wallet is topped up when it runs low.

Also needed: a database and Stripe fake of its own, the fake's `/_fake` controls and this service's port kept private, no email
provider keys (mail goes to the demo inbox), `ADDRESS_LIMIT_MULTIPLIER` left at 1, and `OPS_API_TOKEN` set on web and `edge_api`
so limits count visitors rather than the web server.

Try it at home with `JWALLET_SHARED_DEMO=1 ADDRESS_LIMIT_MULTIPLIER=1 make demo`.

## The guided way

[/demo/start](../../web/app/demo/start) is what the Start button on the front door opens: pay once, pay 500 times at once, try to
cheat, move the shop. The steps are listed in `web/lib/demo/path.ts`, and each is a component in `web/components/start` that fills the
same `Frame`. The first two use the services below; cheating runs in the visitor's browser and the move is a recording.

## One payment across the map

[/engineering](../../web/app/engineering/page.tsx) and the first guided step send one real payment and show when each part had it.

1. `POST /trips` leaves an order for a packet of seeds and starts a trace (`Trips`). In shared mode a visitor gets six, then one every 20
   seconds, and everybody together thirty, then one every four.
2. The web server pays the order as Ines inside that trace (`web/lib/demo/setOff.ts`). Every service passes it on, as always.
3. In the demo each service sends its spans to this process (`POST /v1/traces`), which takes the place of an OpenTelemetry collector.
   They are set to `parentbased_always_off`, so only these payments are traced, and Caddy drops trace headers that come from outside.
4. The database, the sealed record and Stripe's call do not report spans. `Trip::Marks` reads the rows they left. Those rows also say
   when the trip is over, because Stripe's call can overtake its own answer and then books the payment outside the trace.

Only names, times and a short list of numbers leave this process (`Trips::FACTS`). What the page tells of them is in
`web/lib/demo/trip.ts`, and a new part of the system gets a place in `web/lib/demo/map.ts`. `web/lib/demo/tripRecording.json` is a
recorded trip for when none can be sent.

`next dev` loses the trace after it reloads a changed file, and the map then shows only what the rows say. Restart it.

A part that cannot say which payments it had, such as Flink, stands on the map with a `silent` line that says why it stays dark.

## Follow the stolen money

[/demo/thief](../../web/app/demo/thief/page.tsx) steals $240 and passes it from account to account (`Chase`). `POST /chases` opens five new accounts and
sends real transfers through core's `Wallet.transfer`, in this process: three that core's own check finds harmless, then, once Flink has
put them together and `risk.findings` says so, a fourth that is refused. `GET /chases/ID` tells how far it has come.

- The shared demo only observes fraud, because its visitors share accounts. These accounts are nobody's, so `Risk.enforcing` acts on the
  answer for them alone.
- The review it leaves is closed at once, so that the operations desk does not fill up. The finding stays for a day on `/risk/patterns`.
- In shared mode a visitor gets four, then one every 45 seconds, and everybody together twenty, then one a minute. Three run at once.
- When none can be run, or Flink does not answer within 12 seconds, the page plays `web/lib/demo/chaseRecording.json` and says so.

## Following one sale

`POST /sales` leaves an order for a vase, unpaid, at Fern & Field (`Follow`), and "Follow one sale" on the front door sends the visitor to its checkout as
Ines. Only they can pay it. `GET /sales/ID` says whether it is paid and under which number, so that the guide on the page
(`web/lib/demo/tour.ts`) can show the same sale to the shop and to the back office. In shared mode there are six orders to
start with and another every 30 seconds.

## Bursts

[/demo/engine](../../web/app/demo/engine/page.tsx) lets a visitor fire 100 to 500 payments at once and watch. They are real transfers through
core's `Wallet.transfer`, run in this process between twelve wallets nothing else uses (`Burst::People`), so the total has to stay
$1,200.00. Trouble can be ordered (`Burst::Plan`): answers that get lost and are asked for again, everybody paying one person, people
spending more than they have.

- `Burst::Watcher` adds up the twelve wallets every 100 ms, each time as one snapshot. `Burst::Proof` asks the database five
  questions afterwards and the page shows their SQL.
- `Burst::Pace` protects everybody else. It opens a wallet the burst never touches ten times a second: while that is quick one
  more payment may run at once, and when it is slow only half as many. The burst's connections also run at the database's lowest
  priority.
- `Bursts` allows one at a time. In shared mode a visitor gets four, then one a minute, and everybody together twenty, then one
  every two and a half minutes, which bounds the ledger lines a day can add.
- Each burst ends with one `canonical-burst-line` in the log.

Results from other machines are on [/engineering](../../web/app/engineering/page.tsx). To add one, put a row in
`web/lib/demo/measured.ts` with the machine and the command: it shows at the end of the page by itself. A story of its own goes in
`web/components/engineering/stories.ts`, with its picture and whom the idea came from.

## Settings

| Variable | |
| --- | --- |
| `DEMO_DAYS` | Length of the story, 180 |
| `DEMO_SCALE` | How busy the shops are, 0.6. The build takes about as long as there are payments to make |
| `DEMO_UTC_OFFSET` | The audience's time zone, as `date +%z` prints it, so shops are busy during its day, and their reports go by it |
| `JWALLET_SHARED_DEMO`, `DEMO_RESET_HOUR` | See "Putting it online"; the hour is 4, in the audience's time zone |
| `DEMO_BURST_AT_ONCE` | How many payments of a burst may run at once, 8 |
| `DATABASE_URL`, `ADMIN_DATABASE_URL` | Core's role, and root for moving dates and starting over |
| `STRIPE_API_BASE`, `TEMPORAL_ADDRESS`, `DEMO_HOOKS_URL`, `DEMO_STRIPE_WEBHOOK_URL` | Where the rest of the stack is |

A webhook endpoint of Northside Books fails now and then on purpose, so its page has retries to show.

## Tests

`bundle exec rspec` needs no services.
