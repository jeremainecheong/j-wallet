# 0038. Canary releases

Status: accepted (2027-01-01)

## Context

[`release.sh`](../../deploy/k8s/scripts/release.sh) replaces one service at a time and rolls back when a new version does not
start. It did not detect a version that starts but is faulty: one that refuses every tenth valid payment passes its health checks
and is live for everybody within a minute. Tests do not find every fault. [Shadow
testing](0031-a-new-version-must-give-the-same-answers.md) finds wrong responses from `core`, but not faults that appear only in
production: slowness, crashes, or a faulty API or website.

This is for the Kubernetes version. The live demo runs on Compose with one replica of each service and is unchanged.

## Decision

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/canary-dark.svg"><img src="../images/canary-light.svg" width="100%" alt="A canary release on Kubernetes. Requests from the website and from shops go through Istio's waypoint proxy, which sends 95% to the old version and 5% to the new one. Prometheus collects the same metrics for both: errors, rejections, slow calls, crashes and ledger balance checks. Argo Rollouts compares them every 15 seconds. Eight passes in a row move the new version to 25%, then 50%, then 100%. Two failures in a row return all traffic to the old version, which kept running, within seconds. With too little traffic for 30 minutes, the rollout pauses until an operator decides."></picture>

**Gradual traffic shift.** New versions of `core` and `edge_api` get 5% of the requests, then 25%, then half, then all. The old
version keeps all its replicas until the end, so a rollback only shifts traffic and starts nothing. The background services are
updated only after both are fully released.

**Argo Rollouts moves the weights, and the mesh's waypoint proxy does the splitting.** `edge_api` keeps its gRPC connections to
`core` open for hours, so load balancing by address, as a plain Service does, would distribute connections and not calls. The
proxy distributes calls by weight, even with one replica of each version.

**The new version is compared with the old one over the same period.** A fixed limit such as "under 1% errors" is not used: a slow
database or a busy hour would stop a good release, and a version that refuses valid payments produces no errors at all. Every 15
seconds Prometheus compares, for each operation and for all combined, the share of calls that failed, were refused, or took too
long ([the rules](../../observability/prometheus/rules/releases.yml)). A release stops when the new version is worse by a
statistically significant and relevant margin. It also stops when the new version crashes or is unreachable, and when one of the
ledger alerts fires.

**Repeated checks need a stricter test.** With eight checks per step, dozens of operations and eight metrics, a standard
two-proportion test stopped up to 5 in 100 good releases in [a simulation](../../test/recovery/canary_odds.py). So an arcsine
transformation is applied first, which handles rare events better, the threshold is 5 standard errors, and it has to be exceeded
twice in a row. That stopped none of 8,000, and 3 of 16,000 in which both versions had an outage.

**Both versions are weighted equally over time.** Three times the rules blamed the new version for a problem that affected both,
and each time the cause was the measurement: the old version was measured over a longer period; an outage of seconds appeared in
the new version's metrics first; and the new version, which gets most of its calls late in a release, at 50%, had more of them
during a late outage. So in every 15-second interval the old version now has the same weight as the new one, however few calls the
new one gets. All three cases have tests.

**Connection draining.** An open connection keeps its assigned weights until its next response. The proxy removed the new
version's address as soon as its weight was 0, so each open connection got one error at the end of every release, good or bad: 91
in one of them, all successful on retry. Now the proxy always keeps both addresses, no other service may call the canary address,
and a version that is removed runs for another minute. `scripts/check-mesh.py` detects a route to an address without this setting.

**A minimum amount of traffic is required.** With fewer than 200 calls to each version there is not enough data, so the release
waits. After half an hour an operator decides: `release.sh promote` or `release.sh abort`. If Prometheus does not respond for
three minutes, the release stops, because it cannot be monitored.

**The website uses a blue-green release.** A page and its script files must come from one version. Before the switch, a test loads
the public pages of the new version and every file they request. Then all traffic moves at once.

## Not chosen

- **Flagger.** It offers the same features with the same mesh. But it serves traffic from deployments it creates itself
  (`core-primary`), so every command, script and runbook would have to distinguish between the two. With Argo Rollouts there is
  one `core`.
- **More replicas instead of weights.** 5% would need 20 replicas.
- **Sticky assignment of customers.** Without it, one customer's requests can reach both versions within a minute. Both have to
  work with the same database and the same requests anyway ([`db`](../../db/README.md)), and sticky routing through `core` would
  require passing the customer's identity at every hop.
- **Rolling back on the first error.** Every service has some errors. Operators would get used to overriding the check.

## Consequences

- Seven deliberately broken versions were each stopped automatically, the worst after 16 failed first attempts in 8,898 requests,
  and no payment was lost. A good version was fully released in 20 minutes while Argo Rollouts, Prometheus, the proxy and core
  were killed in turn. [All measurements](../scorecard.md#canary-releases).
- A release takes about 10 minutes for each of the two services instead of one. `SKIP_CANARY=1` is for a fix that cannot wait.
- A fault below one percentage point, or in a rarely used operation, can go undetected: [what is detected, and how
  fast](../scorecard.md#canary-releases).
- Database migrations are not released gradually: they apply to everybody at once, before the first service. That is why they may
  only add.
- The waypoint proxy is in the path of every call to `core` and `edge_api`.
- `kubectl` commands for these three services use `rollout` instead of `deployment`.
