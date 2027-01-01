# 0025. Live shop migration between databases

Status: accepted (2026-12-30)

## Source

Stripe migrates live data between its payment databases without downtime and has published the method: [How Stripe's document
databases supported 99.999% uptime with zero-downtime data
migrations](https://stripe.dev/blog/how-stripes-document-databases-supported-99.999-uptime-with-zero-downtime-data-migrations) by
Jimmy Morzaria and Suraj Narkhede (6 June 2024). This design follows the same plan: copy a snapshot, replicate changes, compare,
cut over with a version number, and keep the source up to date so that the move can be reversed. It is a small independent
implementation based on the post, for CockroachDB and a double-entry ledger. The differences are listed below.

## Context

CockroachDB already moves data between the machines of one cluster while it is in use. It does not move it to *another* cluster.
There are reasons to do so: isolating a very busy shop, keeping its data in a certain country, trying a major upgrade on one shop
first, or avoiding a single point of failure for all shops. Such a migration has to be built by the application.

It has to happen while the shop takes payments, and the ledger's rules hold throughout: no payment lost, duplicated or wrongly
refused, and both ledgers balanced at every moment, not only at the end. No transaction spans two clusters.

## Decision

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/moving-dark.svg"><img src="../images/moving-light.svg" width="100%" alt="Moving a shop between two separate CockroachDB clusters while customers pay it. The mover copies a snapshot of the shop, follows every change through a changefeed, and compares all rows. The cutover has four steps: close the source, drain the last changes, check the balances, open the target. It takes 0.33 to 0.44 seconds, and payments that arrive meanwhile wait in core. If the mover crashes, a waiting payment rolls the cutover back after 1.5 seconds. Afterwards changes are replicated the other way, so the shop can move back."></picture>

**One row defines ownership.** `onboarding.merchants.lives_here` says whether this cluster may take money for the shop. At most
one cluster says yes. Every order and payment already locks that row in its own transaction, so the check adds no cost; a refund
now locks it too. Closing it waits for transactions in progress. The routing lookup (`Placement`) is only a hint: a wrong one
costs a retry, never money.

**The copy** starts from a historical snapshot (`AS OF SYSTEM TIME`), which takes no locks, and then follows a changefeed. Changes
are applied up to one timestamp at a time, in one transaction together with that timestamp. The copy is therefore always a
consistent past state of the shop, nothing is applied twice, and a replacement mover reads the resume position from the copy
itself.

**Both ledgers balance.** A copied journal keeps its id and the shop's lines. All other lines, such as wallets and our fees, are
posted to one account, `other_cluster`. So each journal still sums to zero there, and the balances between the clusters must
cancel out to the cent.

**The cutover** has four steps: close the source, apply the last changes to the copy, compare every balance, open the target.
Before the first attempt every row of every table is compared inside the databases, while payments go on. Each cutover has a
version number, and each cluster stores the highest one it has seen. To roll back a cutover, its number is first invalidated on
the target, so that a delayed "open" is rejected, and only then is the source opened again.

**A wallet pays a shop on the other cluster** in three steps, because wallets stay on the home cluster: the money leaves the
wallet, it arrives on the other cluster and pays the order in one transaction, and the result is recorded on the home cluster. The
second step decides the outcome, once per idempotency key. If it is refused, the money returns to the wallet. Refunds use the same
steps in reverse.

## Differences from Stripe's design

| | Stripe's post | here |
|---|---|---|
| Requests during the cutover | fail, and succeed on retry | wait inside core for a few hundred milliseconds, and succeed |
| Recovery when the coordinator crashes during a cutover | not described | waiting payments: after 1.5 seconds any of them can roll it back. No clocks, leases or manual work |
| Order of steps | | every order is checked by a TLA+ model (`proofs/Moves.tla`), with movers that crash or pause during another mover's cutover |
| Data | documents | a ledger that must balance on both clusters at every moment |
| Preventing replication loops | changes are tagged | only the open side is replicated, so no tags are needed |
| Scale | petabytes, thousands of shards | one shop at a time, on a small test setup. Theirs is proven in production, ours in a drill |

## Not chosen

- **Writing to both clusters.** Two writes without a common transaction eventually lead to two ledgers that differ.
- **Two-phase commit.** A coordinator that crashes between the phases leaves the shop's rows locked.
- **A lease with an expiry time.** It is correct only if the clocks are. A version number does not depend on clocks.
- **CockroachDB's own replication between clusters.** It copies whole tables or clusters, not the rows of one shop, and does not know when
  a shop may take money.

## Consequences

- With one cluster nothing changes. The routing is skipped, and `lives_here` is part of a row that is read anyway.
- A payment at a shop elsewhere writes to two clusters one after the other, so it takes longer. See the scorecard.
- **Only shops that sell with orders paid from a wallet can move so far.** Cards, payment links, tills, invoices, subscriptions,
  deals and gift cards use tables that stay at home. `move-shop` lists what prevents the move and changes nothing. A spec fails
  when a new table about shops is not classified as "moves", "stays" or "blocks the move".
- While a shop is on another cluster it gets no payouts, and reports, history and its customer list are computed from the copy on
  the home cluster, which is normally less than a second old.
- If the other cluster becomes unreachable during a cutover, the shop stays closed until it is reachable again, because it is
  unknown whether the other side opened.
- A copy that has not been updated for longer than the database keeps old versions (4 hours) is rebuilt from the start.
- The [sealed log](0023-the-books-are-sealed.md) seals the ledger of the home cluster. Entries made on another cluster are sealed
  when their copy arrives, and the other cluster keeps no log of its own.
- The live demo has one cluster, so nothing moves there. Its page `/demo/move` replays a recorded `make move-drill` instead,
  and says so.

## Since then

[0037](0037-cells.md) (2026-12-31) builds on this. A copy now ignores changes it has already applied, because a changefeed that
restarts inside the database may repeat old ones. And while no cutover is near, the copy on the home cluster is written every two
seconds instead of immediately, which reduces load on a busy database.
