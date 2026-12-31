# Platform

## ServiceDown

**Means.** A service stopped answering its private metrics port for three minutes, or is gone.

**Confirm.** `kubectl -n jwallet get pods`, then `kubectl -n jwallet logs deployment/<service> --previous`.

**Do.** Crash loop after a deploy: roll back. `OOMKilled`: raise its memory limit. Not ready: `/readyz` on port 9394 names the
dependency that fails. What each one stops: `core`, everything; `edge-api`, checkout and the merchant API; `orchestrator` or
`stripe-bridge-worker`, card payments, refunds and payouts; `stripe-bridge`, Stripe's webhooks (Stripe retries for three days); `monitor`, the money alerts.

## MoneyMonitorBlind

**Means.** One of the money checks cannot run, so its alerts would stay silent even if money were wrong. Treat it as an outage of the alarm.

**Do.** The monitor's logs name the error. Permission denied: a migration changed a table behind a `monitoring.*` view. Timeout: a query
needs an index; it may read for at most ten seconds.

## CockroachDown

**Means.** The database is not answering. No payment can start; nothing committed is lost.

**Do.** `kubectl -n jwallet logs cockroach-0`. Disk full is the usual cause, see [DatabaseDiskFilling](#databasediskfilling). Services
reconnect by themselves and must not be restarted. Afterwards trigger `ledger-integrity`.

## CockroachRangesUnavailable

**Means.** Some data has no working copy. On one node this means damaged storage.

**Do.** Do not delete the volume. The CockroachDB console lists the ranges under Problem Ranges. Restore from backup if the node cannot recover.
With servers in several regions it means that two are away: [losing-a-region](losing-a-region.md).

## DatabaseDiskFilling

**Means.** Under 15% of the disk is free. CockroachDB stops accepting writes when it is full.

**Do.** Grow the volume first. Then find what grew: `SHOW TABLES FROM integration;` and the console's Databases page.

## DatabasePoolExhausted

**Means.** Requests queue for a database connection.

**Do.** Usually the database is slow, not the pool small: compare "Statement time" and "CPU used" on **Infrastructure**. Only with spare CPU raise
`CORE_DB_POOL`.

## DatabaseConflicts

**Means.** A transaction lost to others touching the same balance so often that it gave up. The caller got a retryable error; no money moved.

**Do.** A few under load are harmless. Constant ones mean one hot account: open a trace with "serialization conflict" events to see whose.

## TurningPeopleAway

**Means.** Requests arrive faster than edge-api answers them. Pages people only look at are told to come back in a few seconds, which our
web server does for them, so that payments still go through. Nothing is lost.

**Confirm.** **Infrastructure**, "CPU used": the database at its limit is the usual cause. Highest load held per machine: [scorecard](../scorecard.md).

**Do.** Database busy: give it more processors or nodes; more edge-api copies would only make it worse. Database idle: add edge-api and core
copies. One merchant or address behind it all: its rate limit is `RATE_LIMIT_PER_SECOND`.

## PaymentsTurnedAway

**Means.** The same, but so much that looking has been stopped entirely and paying is refused too. Refused payments have not moved any money.

**Do.** As above, now. If one kind of page causes it, take that page down first.

## CallerRefused

**Means.** Core refuses a service without a valid token. Either a deploy left a token out, or something that is not ours is calling core.

**Do.** Core logs `refused <method> from <caller>`. A service of ours: compare `CORE_TOKEN_*` in its Secret and in core's; `deploy/k8s/scripts/secrets.sh`
puts them right. An unknown caller: find which pod it is and treat it as a break-in until explained.

## VaultDown

**Means.** Kubernetes only. Vault gives every pod its database login. Running services keep theirs for at least half an hour more and go on
asking; a pod that starts now gets none and waits. Nothing fails yet.

**Confirm.** `kubectl -n jwallet logs vault-0`. Running but not ready means sealed: it opens itself with the key in Secret `vault-unseal`.

**Do.** `deploy/k8s/scripts/vault.sh setup` repairs what can be repaired, and is safe to repeat. Volume or key lost: nothing in Vault is
worth saving, so delete the StatefulSet `vault`, its volume claim `data-vault-0` and Secret `vault-unseal`, apply the overlay and run it again.
No time left: `deploy/k8s/scripts/vault.sh doors open` lets our services in without a password, and the mesh still keeps everybody else out.
`doors shut` afterwards.

## DatabaseLoginEnding

**Means.** One pod has not got its next database login. When this one ends the pod cannot reach the database.

**Confirm.** Its logs say what Vault answers. All services at once: [VaultDown](#vaultdown). `403`: Vault does not know the service, or its
token is refused.

**Do.** `deploy/k8s/scripts/vault.sh setup`. A new service also needs a line in `deploy/k8s/components/vault/logins.txt`. `500`: Vault cannot
make users; its log has the answer of the database.

## DatabaseCertificateEnding

**Means.** CockroachDB on Kubernetes will not start, nor its scripts get in, with a certificate that has ended.

**Do.** `deploy/k8s/scripts/secrets.sh <env file>` makes a new one in the last 90 days, as every release on AWS does. A minute later
`kubectl -n jwallet exec cockroach-0 -- sh -c 'kill -HUP 1'` (each server, if there are several) makes the database read it.

## WorkflowFailures

**Means.** Workflows of one type end in failure, after all their retries.

**Do.** Temporal, filter by the type and status Failed, open one: the last event has the error. Fix it, and `recovery-sweep` starts it again within five minutes (payments, refunds, payouts and disputes; reset any other).

## LoopStalled

**Means.** A background loop (settlements, event sweep, webhook delivery, mail) has not finished a pass in 15 minutes. Its health check restarts it when it hangs, so it is probably failing.

**Do.** Read its error lines in **Services**. Every pass is safe to repeat; restart it once fixed.

## ErrorLogSpike

**Means.** A service logs many errors. This is a hint about the cause, not a customer problem by itself.

**Do.** **Services**, Errors, grouped by `event`. Lines carry a trace id.

## GilEnabled

**Means.** A Python service runs with the GIL on: correct, but slower. A new dependency without free-threading support usually switched it on.

**Do.** The first log line shows the build. Start it with `-X importtime -W default` to see which module re-enabled the GIL, and pin the previous version. See ADR 0003.

## TelemetryDropped

**Means.** Logs, traces or alert messages are being lost. Payments are not affected.

**Do.** Look at the Alloy, Loki and Tempo pods: full disk or memory limit. For alert messages, check the address in Secret `alertmanager-webhook`.

## Watchdog

**Means.** Always firing, on purpose. If it is missing from Alertmanager, alerts do not arrive and silence means nothing.

**Do.** Check Prometheus is up and its Status, Rules page shows no errors.

## MeshRefused

**Means.** On Kubernetes, a pod tried to reach a service that [its identity](../architecture/0030-services-prove-who-they-are.md) may not call.
The connection was refused and nothing got through. Either somebody is inside a pod and looking around, or a release added a call without adding it to the list.

**Confirm.** The alert names who tried; **Infrastructure**, "Refused", shows what. `kubectl -n istio-system logs daemonset/ztunnel | grep 'policy rejection'` has every
attempt with its address. During the first release with the mesh, connections from before it are cut once and count here too, and a newly started
Prometheus reports old refusals once more. What `components/waypoint` refuses
is answered with 403 and not counted here.

**Do.** A new call of ours: add the caller in `deploy/k8s/components/mesh/access.yaml` and release. Anything else: treat the pod as broken into.
Keep a copy of its logs, delete the pod, and [replace the secrets](../../deploy/k8s/README.md) that service holds.

## MeshUnencrypted

**Means.** A service accepted data that did not come through the mesh, so it could be read on the way. The rule `encrypted-only` makes this impossible, so it is gone or was loosened.

**Do.** `kubectl -n jwallet get peerauthentication` must show `encrypted-only` as `STRICT` and nothing else; applying the release again puts it back.
On a developer's machine `overlays/kind-sandbox/doors.yaml` opens some ports on purpose.

## MeshProxyDown

**Means.** `ztunnel`, which encrypts for every pod of a machine, does not run on one. No pod on that machine can reach another until it is back. It fails closed: nothing is sent unencrypted instead.

**Do.** `kubectl -n istio-system get pods -o wide`, then the logs of the ztunnel on that node. Kubernetes restarts it by itself within seconds. If it
cannot start, move the work away with `kubectl drain <node>`. Payments cut off halfway are [finished by the sweeps](../architecture/reliability.md); nothing needs repairing by hand.

## MeshControlDown

**Means.** `istiod` has been gone for ten minutes. Payments go on: ztunnel keeps the rules and certificates it has. New pods get no certificate and cannot talk, and the certificates in use run out within a day.

**Do.** `kubectl -n istio-system logs deployment/istiod`. `deploy/k8s/scripts/mesh.sh install` puts it back as it was. Do not release or restart services before it runs.

## ReleaseStopped

**Means.** Argo Rollouts judged a new version worse than the one before and gave the old one all traffic back. Customers are fine. This stays
only when nothing put the old version back in writing, because `release.sh` was cut off or someone used `kubectl` by hand.

**Confirm.** `deploy/k8s/scripts/release.sh status` names what was worse. **Releases** shows both versions side by side.

**Do.** `release.sh rollback <tag>` with the tag marked `*` in `release.sh list`. Fix the new version; do not send it again unchanged.

**Never** use `SKIP_CANARY=1` to get a stopped version out. It is for a fix that cannot wait, such as when the books do not add up already:
that stops every gradual release too.

## ReleaseWaiting

**Means.** For half an hour the new version got too few requests (under 200 in 10 minutes) to say whether it is worse. It keeps the share it has.

**Do.** Look at **Releases**. `release.sh promote <service>` goes on to the next share, where it is judged again. `release.sh abort <service>`
gives everything back to the old version.
