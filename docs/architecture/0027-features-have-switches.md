# 0027. Features have switches

Status: accepted (2027-01-01)

## Context

A release reached every shop at once. If prepaid deals went wrong, the way to stop them was to build and release the version before, which takes
minutes at best and takes back everything else in that release too.

## Decision

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/policy-dark.svg"><img src="../images/policy-light.svg" width="100%" alt="Two questions before anything happens. May this person do this? Thirteen rules in Cedar decide 195 actions, inside the service that asks, in under a microsecond; what no rule allows is refused. Is this feature on for this shop? Every copy of core keeps the switches in memory and reads changes twice a second, so a stop arrives within half a second; a feature that keeps failing switches itself off. A switch stops what begins, never what was promised."></picture>

The lower half is this decision; the upper half is [who may do what](0033-who-may-do-what-is-in-one-place.md).

**Staff can switch a feature on for one shop, then for a share of all shops, then for everybody, and off within half a second.** Nine features
have a switch: eight that shops use, such as deals and gift cards, and one about how the work is done, payments that share a transaction
([0024](0024-payments-that-arrive-together-share-a-transaction.md)).

**Three questions, in order.** Is it stopped? Then nobody has it. Did somebody decide about this shop? Then that counts. Otherwise the shop's
number from 0 to 99, a hash of the feature and the shop, is compared with the percentage. The number never changes, so going from 10 to 50
percent only adds shops, and the first ones are different for each feature.

**Every core keeps all switches in memory.** Asking costs no query. Twice a second a core reads one row that changes with every change, over a
connection of its own, so that a stop still arrives while payments queue for the others. When the database does not answer, the switches stay
as they were: trouble there must not turn anything on or off. A core that has never read them refuses to guess.

**A switch stops what begins, never what was promised.** Nobody can buy a deal, and those who did still spend it. Nobody can join a plan, and
members renew and can leave. Refunds always work. A repeated request gets the answer it had before, whatever the switch says now.

**A feature that keeps failing turns itself off.** Core counts the requests that used a feature and failed in a way nobody foresaw: not a
refusal, not a database that is away. Within a minute, 5 failures that are also a fifth of its requests, and more than twice the share that
fails without the feature, turn it off: at that shop, or for everybody once it has failed at three. Then an alert goes out
([runbook](../runbooks/features.md)). It never turns itself on again, because only a person can know that it is mended.

**Staff decide in the console**, or with `bin/feature` in core when the console is what is broken. Each change is kept with who and why. Turning
more on is refused when somebody else changed the switch meanwhile. Turning off never is.

## Adding a switch

Name the feature in `packs/features/app/public/features/catalog.rb` with 0 percent, and call `Features.require!("name", merchant_id)` where
something new begins, inside the idempotent block. Take the switch out once the feature is settled and nobody would want to stop it.

## Where the ideas come from

- Stripe, [Scaling your API with rate limiters](https://stripe.com/blog/rate-limiters) by Paul Tarjan: feature flags as an escape valve for people
  when something automatic goes wrong. We use the same idea for the fast way of saving payments.
- Pete Hodgson, [Feature Toggles](https://martinfowler.com/articles/feature-toggles.html): the difference between switches for a release and for
  running the system, shops that stay in the same group, and that each switch costs something to keep.

## Why not a service for it

LaunchDarkly and others do this well and cost money each month. [OpenFeature](https://openfeature.dev) with a server of its own is free, and one
more thing to run. We have one program that decides about money, and the switches are a few rows beside it.

## Consequences

Measured on one 4 vCPU machine with everything on it (`make feature-drill`):

- **A stop reaches the other copies of core in 0.19 seconds, and 0.42 at worst**, over 20 stops while 8 clients made invoices without a pause at
  two copies. The copy that took the change began nothing new after it had answered.
- **A broken fast way of paying healed by itself in 0.15 seconds.** 200 buyers paid at a core whose shared payments always failed, 16 at a time. The
  first 16 got an error, and the app's second try with the same key went through. All 200 paid, none twice.
- Asking costs 0.4 microseconds, or 1.5 when the shop's number has to be worked out. A payment takes milliseconds.

What it does not do:

- Core judges each copy by itself, so a feature that fails rarely on many copies takes longer to be noticed.
- It notices errors, not wrong answers. A feature that calculates a price wrongly without failing has to be stopped by a person.
- Between the stop and the other copies hearing of it, something new can still begin. It is then finished like any other.
