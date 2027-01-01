# 0027. Feature flags

Status: accepted (2027-01-01)

## Context

A release reached every shop at once. If prepaid deals failed, the only way to stop them was to roll back the whole release, which
takes minutes at best and also removes every other change in it.

## Decision

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/policy-dark.svg"><img src="../images/policy-light.svg" width="100%" alt="Authorization and feature flags. Thirteen Cedar policies decide 195 actions, inside the calling service, in under a microsecond; anything not allowed by a policy is denied. Every replica of core keeps the feature flags in memory and reads changes twice a second, so a change applies within half a second; a feature that keeps failing is turned off automatically. A flag stops new operations and lets existing ones finish."></picture>

The lower half shows this decision; the upper half shows [centralised permissions](0033-who-may-do-what-is-in-one-place.md).

**Staff can enable a feature for one shop, then for a percentage of shops, then for all, and disable it within half a second.**
Nine features have a flag: eight that shops use, such as deals and gift cards, and one internal, group commit
([0024](0024-payments-that-arrive-together-share-a-transaction.md)).

**Evaluation order.** If the feature is stopped, it is off for everybody. If there is a setting for this shop, it applies.
Otherwise the shop's bucket from 0 to 99, a hash of the feature and the shop, is compared with the rollout percentage. The bucket
never changes, so going from 10 to 50 percent only adds shops, and the first shops differ per feature.

**Every core replica keeps all flags in memory.** Evaluating a flag needs no query. Twice a second a replica reads one version row
that changes with every update, over a dedicated connection, so that a stop still arrives while payments queue for the others.
When the database does not respond, the flags keep their last values. A replica that has never loaded them raises an error instead
of assuming a default.

**A flag stops new operations, never existing commitments.** With deals off, nobody can buy one, but existing credit can still be
spent. With subscriptions off, nobody can join a plan, but members still renew and can cancel. Refunds always work. A repeated
request returns its original response, whatever the flag's current state.

**A feature that keeps failing is disabled automatically.** Core counts the requests that used a feature and failed with an
unexpected error, which excludes refusals and database outages. A feature is disabled if, within a minute, it has 5 failures that
are also a fifth of its requests and more than twice the failure rate without the feature. It is disabled for that shop, or for
all shops once it has failed at three. An alert is then sent ([runbook](../runbooks/features.md)). It is never re-enabled
automatically, because a person has to confirm the fix.

**Staff manage flags in the console**, or with `bin/feature` in core if the console itself is down. Each change is logged with its
author and reason. Widening a rollout is refused if somebody else changed the flag in the meantime. Disabling is never refused.

## Adding a flag

Name the feature in `packs/features/app/public/features/catalog.rb` with 0 percent, and call
`Features.require!("name", merchant_id)` where something new begins, inside the idempotent block. Remove the flag once the feature
is stable and no longer needs to be stopped.

## Sources

- Stripe, [Scaling your API with rate limiters](https://stripe.com/blog/rate-limiters) by Paul Tarjan: feature flags as a manual
  override when an automatic mechanism fails. We use the same idea for group commit.
- Pete Hodgson, [Feature Toggles](https://martinfowler.com/articles/feature-toggles.html): the difference between release toggles
  and ops toggles, stable cohorts, and the maintenance cost of each flag.

## Why not a separate service

LaunchDarkly and similar services have a monthly cost. [OpenFeature](https://openfeature.dev) with a self-hosted server is free,
but one more system to run. Only one service here decides about money, and the flags are a few rows in its database.

## Consequences

Measured on one 4 vCPU machine that ran every service (`make feature-drill`):

- **A stop reaches the other replicas of core in 0.19 seconds, and 0.42 at worst**, over 20 stops while 8 clients continuously
  created invoices on two replicas. The replica that handled the change started no new operation after it had responded.
- **A broken group commit was disabled automatically in 0.15 seconds.** 200 buyers paid, 16 at a time, at a core whose group
  commit always failed. The first 16 got an error, and the app's retry with the same idempotency key succeeded. All 200 paid, none
  twice.
- Evaluating a flag takes 0.4 microseconds, or 1.5 if the shop's bucket has to be computed. A payment takes milliseconds.

Limits:

- Each replica counts its own failures, so a feature that fails rarely on many replicas takes longer to be detected.
- It detects errors, not wrong results. A feature that calculates a wrong price without failing has to be stopped by a person.
- Until a stop reaches the other replicas, new operations can still start there. They are completed normally.
