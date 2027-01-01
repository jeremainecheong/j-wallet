# Platform

## ServiceDown

**Means.** A service stopped answering its private metrics port for three minutes, or is gone.

**Confirm.** `kubectl -n jwallet get pods`, then `kubectl -n jwallet logs deployment/<service> --previous`.

**Do.** Crash loop after a deploy: roll back. `OOMKilled`: raise its memory limit. Not ready: `/readyz` on port 9394 names the
dependency that fails. What each one stops: `core`, everything; `edge-api`, checkout and the merchant API; `orchestrator` or
`stripe-bridge-worker`, card payments, refunds and payouts; `stripe-bridge`, Stripe's webhooks (Stripe retries for three days); `monitor`, the money alerts.

## MoneyMonitorBlind

**Means.** One of the money checks cannot run, so its alerts would not fire even if the ledger were wrong. Treat it as an outage
of the monitoring.

**Do.** The monitor's logs name the error. Permission denied: a migration changed a table behind a `monitoring.*` view. Timeout: a query
needs an index; it may read for at most ten seconds.

## CockroachDown

**Means.** The database is not answering. No payment can start; nothing committed is lost.

**Do.** `kubectl -n jwallet logs cockroach-0`. Disk full is the usual cause, see [DatabaseDiskFilling](#databasediskfilling).
Services reconnect automatically and must not be restarted. Afterwards trigger `ledger-integrity`.

## CockroachRangesUnavailable

**Means.** Some data has no available replica. On one node this means damaged storage.

**Do.** Do not delete the volume. The CockroachDB console lists the ranges under Problem Ranges. Restore from backup if the node
cannot recover. With servers in several regions it means that two regions are down: [losing-a-region](losing-a-region.md).

## DatabaseDiskFilling

**Means.** Under 15% of the disk is free. CockroachDB stops accepting writes when it is full.

**Do.** Grow the volume first. Then find what grew: `SHOW TABLES FROM integration;` and the console's Databases page.

## DatabasePoolExhausted

**Means.** Requests queue for a database connection.

**Do.** Usually the database is slow, not the pool small: compare "Statement time" and "CPU used" on **Infrastructure**. Only with spare CPU raise
`CORE_DB_POOL`.

## DatabaseConflicts

**Means.** A transaction conflicted with others on the same balance so often that it exhausted its retries. The caller got a
retryable error; no money moved.

**Do.** A few under load are harmless. Constant ones mean one hot account: open a trace with "serialization conflict" events to see whose.

## TurningPeopleAway

**Means.** Requests arrive faster than edge-api can process them. Read-only requests are rejected and told to retry after a few
seconds, which our web server does automatically, so that payments still go through. Nothing is lost.

**Confirm.** **Infrastructure**, "CPU used": the database at its limit is the usual cause. Maximum load per machine:
[scorecard](../scorecard.md).

**Do.** Database saturated: give it more CPU or nodes; more edge-api replicas would only make it worse. Database idle: add
edge-api and core replicas. One merchant or IP address causing it: its rate limit is `RATE_LIMIT_PER_SECOND`.

## PaymentsTurnedAway

**Means.** The same, but the overload is so high that all read-only requests are rejected and payments are rejected too. Rejected
payments have not moved any money.

**Do.** As above, immediately. If one page causes the load, disable that page first.

## CallerRefused

**Means.** Core refuses a service without a valid token. Either a deploy omitted a token, or an unknown client is calling core.

**Do.** Core logs `refused <method> from <caller>`. One of our services: compare `CORE_TOKEN_*` in its Secret and in core's;
`deploy/k8s/scripts/secrets.sh` corrects them. An unknown caller: identify the pod and treat it as a security incident until
explained.

## VaultDown

**Means.** Kubernetes only. Vault issues every pod's database credentials. Running services keep theirs for at least another half
an hour and keep retrying; a pod that starts now gets none and waits. Nothing fails yet.

**Confirm.** `kubectl -n jwallet logs vault-0`. Running but not ready means sealed: it unseals automatically with the key in
Secret `vault-unseal`.

**Do.** `deploy/k8s/scripts/vault.sh setup` repairs the configuration and is safe to repeat. Volume or key lost: Vault stores no
data that needs recovery, so delete the StatefulSet `vault`, its volume claim `data-vault-0` and Secret `vault-unseal`, apply the
overlay and run it again. If the credentials are about to expire: `deploy/k8s/scripts/vault.sh doors open` allows our services to
connect without a password, while the mesh still blocks all other clients. Run `doors shut` afterwards.

## DatabaseLoginEnding

**Means.** One pod has not received its next database credentials. When the current ones expire, the pod loses access to the
database.

**Confirm.** Its logs show Vault's response. All services at once: [VaultDown](#vaultdown). `403`: Vault does not know the
service, or rejects its token.

**Do.** `deploy/k8s/scripts/vault.sh setup`. A new service also needs a line in `deploy/k8s/components/vault/logins.txt`. `500`:
Vault cannot create users; its log has the database's error.

## DatabaseCertificateEnding

**Means.** The certificate of CockroachDB on Kubernetes expires soon. With an expired certificate the database does not start and
its scripts cannot connect.

**Do.** `deploy/k8s/scripts/secrets.sh <env file>` issues a new one in the last 90 days, as every release on AWS does. A minute
later `kubectl -n jwallet exec cockroach-0 -- sh -c 'kill -HUP 1'` (each server, if there are several) makes the database reload
it.

## WorkflowFailures

**Means.** Workflows of one type end in failure, after all their retries.

**Do.** In Temporal, filter by the type and status Failed and open one: the last event has the error. Fix it, and `recovery-sweep`
starts it again within five minutes (payments, refunds, payouts and disputes; reset any other).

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

**Means.** This alert always fires, by design. If it is missing from Alertmanager, alerts are not being delivered.

**Do.** Check Prometheus is up and its Status, Rules page shows no errors.

## MeshRefused

**Means.** On Kubernetes, a pod tried to reach a service that [its identity](../architecture/0030-services-prove-who-they-are.md)
may not call. The connection was refused and nothing got through. Either a pod has been compromised, or a release added a call
without adding it to the allow list.

**Confirm.** The alert names the caller; **Infrastructure**, "Refused", shows the target.
`kubectl -n istio-system logs daemonset/ztunnel | grep 'policy rejection'` has every attempt with its address. During the first
release with the mesh, existing connections are closed once and count here too, and a newly started Prometheus reports old
refusals again. What `components/waypoint` refuses is answered with 403 and not counted here.

**Do.** A new call of ours: add the caller in `deploy/k8s/components/mesh/access.yaml` and release. Anything else: treat the pod
as compromised. Keep a copy of its logs, delete the pod, and [replace the secrets](../../deploy/k8s/README.md) that service holds.

## MeshUnencrypted

**Means.** A service accepted traffic that did not come through the mesh and was therefore unencrypted. The rule `encrypted-only`
prevents this, so it was removed or changed.

**Do.** `kubectl -n jwallet get peerauthentication` must show `encrypted-only` as `STRICT` and nothing else; applying the release
again puts it back. On a developer's machine `overlays/kind-sandbox/doors.yaml` intentionally opens some ports.

## MeshProxyDown

**Means.** `ztunnel`, which encrypts for every pod of a machine, is not running on one machine. No pod on that machine can reach
another until it is back. It fails closed: nothing is sent unencrypted.

**Do.** `kubectl -n istio-system get pods -o wide`, then the logs of the ztunnel on that node. Kubernetes restarts it
automatically within seconds. If it cannot start, move the workload with `kubectl drain <node>`. Interrupted payments are
[finished by the sweeps](../architecture/reliability.md); nothing needs repairing by hand.

## MeshControlDown

**Means.** `istiod` has been gone for ten minutes. Payments continue: ztunnel keeps its current rules and certificates. New pods
get no certificate and cannot communicate, and the certificates in use expire within a day.

**Do.** `kubectl -n istio-system logs deployment/istiod`. `deploy/k8s/scripts/mesh.sh install` puts it back as it was. Do not release or restart services before it runs.

## ReleaseStopped

**Means.** Argo Rollouts found a new version worse than the previous one and returned all traffic to the old version. Customers
are not affected. The alert persists only if the old version was not restored in the configuration, because `release.sh` was
interrupted or somebody used `kubectl` manually.

**Confirm.** `deploy/k8s/scripts/release.sh status` names the failed metric. **Releases** shows both versions side by side.

**Do.** `release.sh rollback <tag>` with the tag marked `*` in `release.sh list`. Fix the new version; do not release it again
unchanged.

**Never** use `SKIP_CANARY=1` to release a stopped version. It is for an urgent fix, for example when the ledger already does not
balance, which also stops every canary release.

## ReleaseWaiting

**Means.** For half an hour the new version got too few requests (under 200 in 10 minutes) for a comparison. It keeps its current
share of the traffic.

**Do.** Look at **Releases**. `release.sh promote <service>` continues to the next step, where it is compared again.
`release.sh abort <service>` returns all traffic to the old version.
