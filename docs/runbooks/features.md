# Features and their switches

Staff turn a feature on and off under Features in the ops console. If the console is what is broken, `bin/feature` in the core container
does the same: `bin/feature list`, `bin/feature stop deals you@example.com "wrong totals"`. Every core follows within a second. How it works:
[decision 0027](../architecture/0027-features-have-switches.md).

## FeatureTurnedItselfOff

**Means.** Requests that use the feature kept failing in a way nobody foresaw, so core turned it off: at one shop, or for everyone once it
failed at three. What customers already hold still works, and nothing new begins. If the feature is `shared_payments`, payments go on one by one:
nobody notices, but fewer fit in a second.

**Confirm.** The feature's page in the console says when, and how many requests failed. Core's logs have the errors from the minute before
`feature.stopped_by_itself`.

**Do.** Usually a release broke it: roll back or mend it first. It never turns on again by itself. Then turn it on for one shop, look at it for a
few minutes, and turn it on for everyone. If it turns off again, it is not mended.

If many shops ask about it meanwhile, say so on the [status page](status-page.md).

## FeatureSwitchesStale

**Means.** A core has not been able to read the switches for a minute. It keeps the ones it knew, so nothing changes for customers, but it
would miss a stop.

**Do.** Its logs say why under `features.trouble`. If the database is down, start at [CockroachDown](platform.md#cockroachdown). If only this
core is affected, restart it: a new one reads the switches before it takes requests. To stop a feature meanwhile, stop it as usual and then
restart this core.
