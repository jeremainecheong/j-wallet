# 0025. A shop can change databases while it sells

Status: accepted (2026-12-30)

## Where this comes from

Stripe moves live data between the databases behind its payments without anybody noticing, and wrote down how: [How Stripe's
document databases supported 99.999% uptime with zero-downtime data
migrations](https://stripe.dev/blog/how-stripes-document-databases-supported-99.999-uptime-with-zero-downtime-data-migrations)
by Jimmy Morzaria and Suraj Narkhede (6 June 2024). The plan here is theirs: copy a snapshot, follow the changes, compare, switch behind a
version number, and keep the old side up to date so that one can go back. This is our own small version of it, written from the post, for
CockroachDB and a double-entry ledger. What we did differently is listed below.

## Context

CockroachDB already moves data between the machines of one cluster while it is in use. It does not move it to *another* cluster. There
are reasons to want one: a shop so busy that it should not share a database with everybody else, books that must stay in a certain country,
a major upgrade tried on one shop first, or never having all shops behind one fault. That move is ours to make.

It has to happen while the shop takes payments, and the ledger's rules hold throughout: no payment lost, doubled or wrongly refused, and
both sets of books balanced at every moment, not only at the end. No transaction spans two clusters.

## Decision

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/moving-dark.svg"><img src="../images/moving-light.svg" width="100%" alt="Moving a shop between two separate CockroachDB clusters while customers pay it. The mover copies the shop as it was at one moment, follows every change through a changefeed, and compares all rows. Then it switches in four steps: close the old side, let the copy hear the last changes, compare the balances, open the new side. That takes 0.33 to 0.44 seconds, and payments that arrive meanwhile wait in core. If the mover dies, a waiting payment undoes the switch after 1.5 seconds. Afterwards the changes flow the other way, so the shop can go back."></picture>

**One row decides.** `onboarding.merchants.lives_here` says whether this cluster may take money for the shop. At most one cluster says yes.
Every order and payment already locks that row in its own transaction, so there the check costs nothing extra; a refund now locks it too.
Closing it waits for whatever is under way. Finding the right cluster (`Placement`) is only a guess: a wrong one costs a try, never money.

**The copy** starts from the past (`AS OF SYSTEM TIME`), which takes no locks, and then follows a changefeed. Changes are written up to
one moment at a time, in one transaction together with that moment. The copy is therefore always the shop as it once was, nothing is
applied twice, and whoever takes over reads where to go on from the copy itself.

**The books balance on both sides.** A copied journal keeps its id and the shop's lines. The lines of everybody else, such as wallets and
our fees, go to one account, `other_cluster`. So each journal still adds up to zero there, and what the clusters owe each other must
cancel out to the cent.

**The switch** has four steps: close the old side, let the copy get the last changes, compare every balance, open the new side. Before the
first attempt every row of every table is compared inside the databases, while payments go on. Each switch has a number, and each
cluster remembers the highest one it saw. To undo a switch, its number is used up on the new side first, so that a late "open" finds it
gone, and only then does the old side open again.

**A wallet pays a shop on the other cluster** in three steps, because wallets stay at home: the money leaves the wallet, it arrives
there and pays the order in one transaction, and the answer is noted at home. The middle step decides, once per key. If it is refused,
the money goes back to the wallet. A refund comes home the same way.

## What is different from Stripe's

| | Stripe's post | here |
|---|---|---|
| Requests during the switch | fail, and succeed when they are sent again | wait inside core for the few hundred milliseconds it takes, and succeed |
| Who ends a switch whose coordinator died | not described | the payments that wait: after 1.5 seconds any of them may undo it. No clocks, leases or people |
| Order of steps | | every order is checked by a model (`proofs/Moves.tla`), with movers that die or sleep through somebody else's switch |
| Books | documents | a ledger that must balance on both clusters at every moment |
| Keeping the change streams from going round in circles | changes are tagged | only the side that is open is ever followed, so no tags |
| Scale | petabytes, thousands of shards | one shop at a time, on a laptop-sized setup. Theirs is proven in production, ours in a drill |

## Not chosen

- **Writing to both clusters.** Two writes without a common transaction are two sets of books that differ sooner or later.
- **Two-phase commit.** A coordinator that dies between the phases leaves the shop's rows locked.
- **A lease that runs out.** It is right only while the clocks are. A number that is used up needs none.
- **CockroachDB's own replication between clusters.** It copies whole tables or clusters, not the rows of one shop, and does not know when
  a shop may take money.

## Consequences

- With one cluster nothing changes. The routing is skipped, and `lives_here` is part of a row that is read anyway.
- A payment at a shop elsewhere writes to two clusters one after the other, so it takes longer. See the scorecard.
- **Only shops that sell with orders paid from a wallet can move so far.** Cards, payment links, tills, invoices, subscriptions, deals
  and gift cards use tables that stay at home. `move-shop` names what stands in the way and changes nothing. A spec fails when a new
  table about shops is not sorted into "moves", "stays" or "stands in the way".
- While a shop is away it is not paid out, and reports, history and its customers list are worked out from the copy at home,
  normally less than a second old.
- When the other cluster cannot be reached at the moment of a switch, the shop stays closed until it can: nobody may guess whether the
  other side opened.
- A copy that nobody kept up to date for longer than the database keeps old versions (4 hours) is made again from the start.
- The [sealed log](0023-the-books-are-sealed.md) seals home's books. Entries made elsewhere are sealed when their copy arrives at home,
  and the other cluster keeps no log of its own.
- The live demo has one cluster, so nothing moves there. Its page `/demo/move` replays a recorded `make move-drill` instead,
  and says so.

## Since then

[0037](0037-cells.md) (2026-12-31) builds on this. A copy now ignores a change it has heard before, because a changefeed that restarts inside the database may
repeat old ones. And while no switch is near, the copy at the old home is written every two seconds instead of at once, which spares a busy database.
