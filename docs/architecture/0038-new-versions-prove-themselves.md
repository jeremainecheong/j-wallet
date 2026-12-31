# 0038. A new version proves itself on a few customers first

Status: accepted (2027-01-01)

## Context

[`release.sh`](../../deploy/k8s/scripts/release.sh) replaces one service at a time and goes back when a new version does not start. It
did not notice a version that starts and is wrong: one that refuses every tenth good payment is ready, healthy, and live for everybody
within a minute. Tests do not find everything. [Comparing its answers on a private copy](0031-a-new-version-must-give-the-same-answers.md)
finds wrong answers of `core`, and not what shows only at work: slowness, crashes, or a faulty API or website.

This is for the Kubernetes version. The live demo runs on Compose with one copy of everything, and nothing changes there.

## Decision

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/canary-dark.svg"><img src="../images/canary-light.svg" width="100%" alt="A gradual release on Kubernetes. Requests from the website and from shops go through Istio&#x27;s waypoint proxy, which sends 95% to the old version and 5% to the new one. Prometheus compares the two at the same moment: failed, refused and slow calls, crashes, and whether the books still add up. Argo Rollouts asks every 15 seconds. No worse eight times in a row: the new version goes to 25%, to 50%, to everybody. Worse twice in a row: the old version, which never stopped, has everything back within seconds. Too quiet to tell for half an hour: a person decides."></picture>

**A few customers' requests first.** `core` and `edge_api` get 5% of the requests, then 25%, then half, then all. The old version keeps all
its copies until the end, so going back is moving the traffic, not starting anything. The background services follow only when the new
version of both has been live for everybody.

**Argo Rollouts moves the weights, and the mesh's waypoint proxy does the splitting.** `edge_api` keeps its gRPC connections to `core`
open for hours, so choosing between addresses, as a plain Service does, would share out connections and not calls. The proxy shares out
calls, by weight, with one copy of each version.

**The new version is compared with the old one, at the same moment.** Not with a limit such as "under 1% errors": a slow database or a
busy hour would stop a good release, and a version that refuses good payments has no errors at all. Every 15 seconds Prometheus
compares, for each operation and for all together, the share of calls that failed, that were refused, and that took too long
([the rules](../../observability/prometheus/rules/releases.yml)). A release stops when the new version is worse by more than
chance explains and by enough to matter. It also stops when the new version crashes or cannot be reached, and when one of the alerts about
the books fires.

**Looking often makes chance look like a fault.** Eight looks at each step, dozens of operations, eight ways to be worse: the usual
two-proportion test stopped up to 5 in 100 good releases in [a simulation](../../test/recovery/canary_odds.py). So the shares go through an
arcsine first, which keeps rare events honest, the bar is 5 standard errors, and it has to be crossed twice in a row. That stopped none of 8,000,
and 3 of 16,000 in which both versions had an outage.

**Both are judged by the same moments.** Three times the rules blamed the new version for trouble that had hit both, and each time the counting
was at fault: the old version was counted over a longer time; an outage of seconds was read on the new version first; and the new version,
which gets most of its calls late in a release, at 50%, had more of them in a late outage. So every 15 seconds the old version now
counts exactly as much as the new one, however few calls the new one gets. All three have tests.

**The version that leaves stays known until nobody asks for it.** An open connection keeps the share it was given until its next answer.
The proxy forgot the new version's address as soon as its share was 0, so each open connection got one error at the end of every release,
good or bad: 91 in one of them, all fine at the second try. Now the proxy always knows both addresses, nobody else may call the new
one's, and a version that leaves runs for another minute. `scripts/check-mesh.py` notices when a route leads to an address without this.

**Too quiet is not good.** Without 200 calls to each version nobody knows, so the release waits. After half an hour a person decides:
`release.sh promote` or `release.sh abort`. When Prometheus does not answer for three minutes, the release stops: nobody is watching.

**The website is switched all at once.** A page and its script files must come from one version. The new one is opened by a checker that loads
the public pages and every file they ask for. Then everybody gets it.

## Not chosen

- **Flagger.** It would do this too, with the same mesh. It serves from copies it makes itself (`core-primary`), so every command, script and
  runbook would have to know which of the two is meant. With Argo Rollouts there is one `core`.
- **More copies instead of weights.** 5% would need 20 copies.
- **Always the same customers.** A customer whose requests go to both versions can see both within a minute. Both have to work with the
  same database and the same requests anyway ([`db`](../../db/README.md)), and following customers through `core` would mean passing on who
  they are at every hop.
- **Going back by the first error.** Every service has some. It would teach people to press "go on".

## Consequences

- Seven versions broken on purpose were each stopped by themselves, the worst after 16 failed first tries in 8,898 requests, and no payment
  was lost. A good one went live in 20 minutes with Argo Rollouts, Prometheus, the proxy and core killed on the way. [All
  measurements](../scorecard.md#gradual-releases).
- A release takes about 10 minutes for each of the two services instead of one. `SKIP_CANARY=1` is for a fix that cannot wait.
- A fault smaller than a point, or in something few people do, can get through: [what it notices, and after how long](../scorecard.md#gradual-releases).
- Database changes are not tried on a few customers: they reach everybody at once, before the first service. That is why they may only add.
- The waypoint proxy is in the way of every call to `core` and `edge_api`.
- `kubectl` commands for these three services say `rollout` where they said `deployment`.
