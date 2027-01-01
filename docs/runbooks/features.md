# Feature flags

Staff turn a feature on and off under Features in the ops console. If the console is down, `bin/feature` in the core container
does the same: `bin/feature list`, `bin/feature stop deals you@example.com "wrong totals"`. Every core replica applies the change
within a second. Design: [decision 0027](../architecture/0027-features-have-switches.md).

## FeatureTurnedItselfOff

**Means.** Requests that use the feature kept failing with unexpected errors, so core disabled it: for one shop, or for everyone
once it failed at three. Existing customer entitlements still work, but no new operations start. If the feature is
`shared_payments`, payments are processed one by one: customers are not affected, but throughput is lower.

**Confirm.** The feature's page in the console says when, and how many requests failed. Core's logs have the errors from the minute before
`feature.stopped_by_itself`.

**Do.** Usually a release caused it: roll back or fix it first. It is never re-enabled automatically. Then enable it for one shop,
monitor it for a few minutes, and enable it for everyone. If it is disabled again, the fault is not fixed.

If many shops ask about it in the meantime, post an update on the [status page](status-page.md).

## FeatureSwitchesStale

**Means.** A core replica has not been able to read the flags for a minute. It keeps the last known values, so nothing changes for
customers, but it would not receive a stop.

**Do.** Its logs say why under `features.trouble`. If the database is down, start at [CockroachDown](platform.md#cockroachdown).
If only this replica is affected, restart it: a new one reads the flags before it accepts requests. To stop a feature in the
meantime, stop it as usual and then restart this replica.
