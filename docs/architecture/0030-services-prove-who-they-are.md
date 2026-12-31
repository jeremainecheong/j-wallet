# 0030. Services prove who they are, and what they say to each other is encrypted

Status: accepted (2027-01-01). For Kubernetes; Docker Compose, and the live demo that runs on it, stay as they are.

## Context

People, shops, staff and Stripe all prove who they are before anything happens ([Security](security.md)). Our own services did so only
towards core, with a token, and everything between them went over the network as plain text. We listened on a Kubernetes machine for nine
seconds while people paid: **1,209 database writes and 4,453 reads could be read word for word.** And any pod that had been broken into could
open a connection to the database, to Kafka or to Redis, because nothing asked who was calling.

TLS in every service would mean certificates, their renewal and a list of callers in Ruby, Python, TypeScript, CockroachDB, Kafka, Redis,
Postgres and Temporal, each in its own way. A service mesh does it once, underneath all of them.

## Decision

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/mesh-dark.svg"><img src="../images/mesh-light.svg" width="100%" alt="The service mesh on Kubernetes. Every service has a name that a certificate proves. Istio&#x27;s ztunnel, one small proxy per machine, encrypts every connection between them: Traefik to web, web to edge_api, edge_api to core, core to CockroachDB, and the same for Kafka, Redis and Temporal. Istiod gives out the certificates and the list of who may call whom. A pod that is not on the list for a service is refused, and so is a connection without a certificate. Of 1,353 connections tried, the 90 allowed ones worked and 1,263 were refused."></picture>

**Istio in its ambient mode.** One small proxy per machine (`ztunnel`) encrypts for all pods on it. No service was changed, and no pod got a
second container.

**Everybody has a name.** Each service runs under its own service account, and the mesh gives it a certificate for that name, replaced
every day without anybody doing anything. The key never leaves the machine's proxy. A name cannot be claimed with an address or a label.

**What is not encrypted is refused, and what is not listed is refused.** [`access.yaml`](../../deploy/k8s/components/mesh/access.yaml) says who
may call whom, on which port. The web server may call edge_api and not the database. `check-mesh.py` compares the list with what every
overlay would run, without a cluster, so a new service cannot be forgotten.

**Core still asks for its token.** The mesh says which service calls; core's own list says which calls that service may make. Either one alone
would have to fail before money could move. NetworkPolicies stay for the same reason.

**A proxy that reads requests only where one is needed.** Encrypting a connection does not take reading it. Sending 5% of the requests to a new
version does, so [`components/waypoint`](../../deploy/k8s/components/waypoint/kustomization.yaml) adds such a proxy in front of core, edge_api
and web, for overlays that release gradually.

## Checked

On a real single-machine k3s cluster, with the offline Stripe fake. `make mesh-drill` and `make mesh-kill-drill` do it again.

| | |
|---|---|
| Listening again, with a marker sent in the open and one through the mesh | the first was heard, the second was not. No SQL in 13,817 packets |
| Every service's identity, one from another namespace and one without a certificate, tried on every port of every service: 1,353 connections | 90 are allowed and worked. The other 1,263 were refused |
| Switched on in a running shop, by an ordinary release | 1,944 requests, none failed. All 591 payments were in the books |
| The proxy killed and replaced, then the certificate server taken away during a release of core, edge_api and web | 1 of 1,089 requests had to be sent again. All 351 payments were in the books |

The last one failed at first: Kubernetes thought the new edge_api was ready although it had no certificate and could reach nobody, and
took the old one away. 165 of 836 requests failed until the certificate server was back (no payment was lost). New copies of web, edge_api and the
webhook receiver now count as started only when they have reached what they need.

## What it costs

Speed, measured on one machine with four virtual processors that ran everything, the database too. Three rounds of each, in turns; the
median of the three. The rounds of one kind differ from each other by up to a third, so small differences mean little.

| | no mesh | mesh | mesh and waypoint |
|---|---|---|---|
| Balance, one person at a time, half within | 6.3 ms | 8.5 ms | 10.5 ms |
| Payment, one person at a time, half within | 43 ms | 48 ms | 58 ms |
| Balances a second, eight people without a pause | 312 | 248 | 220 |
| Payments a second, eight people without a pause | 44 | 39 | 39 |

A payment is some seven trips to the database, and each passes the proxy twice. Nobody notices 5 milliseconds, but a machine that is
completely busy does 12 to 20% less. We pay that for books that cannot be listened to. The proxy that reads requests stays off until it is needed.

Everything else:

- Money: nothing. Istio is Apache 2.0, and its finished stable releases are free.
- About 140 MB of memory and 0.05 of a processor on an idle machine.
- **It fails closed.** Without `ztunnel` no pod on that machine can talk. Kubernetes starts it again within a second or two.
- Without `istiod` everything goes on, but new pods cannot join, and certificates run out within a day. Four alerts watch all this
  ([runbook](../runbooks/platform.md#meshrefused)).
- One more thing to upgrade, three or four times a year: the version and its checksums are at the top of `scripts/mesh.sh`.

## Not chosen

- **Linkerd.** Simpler, and also Apache 2.0. But finished stable releases come only from its maker, Buoyant, and companies of 50 people or more pay for
  them. The free ones are weekly "edge" builds.
- **Istio with a proxy in every pod.** The older way. Some 30 more containers on a machine meant to be small, and every pod restarts to upgrade it.
- **Cilium or WireGuard between machines.** Encrypts between machines only, and we often have one. It knows addresses, not who is calling.
- **TLS in each service, with cert-manager.** Eight different setups to keep right. It would work without Kubernetes, which nobody needs yet.

## Consequences

- A new service that listens needs a rule, and a new call needs its caller added. Forgetting it shows as a refused connection, an alert, and
  usually a failed check first.
- Taking a caller *off* the list belongs in the release after the one that stops calling. During a release the old copies still call.
- Traefik is in the mesh too, so what comes from outside is encrypted from there on. `kubectl port-forward` still works, because it enters the pod itself.
- On a developer's kind cluster a few ports accept unencrypted connections from the laptop (`overlays/kind-sandbox/doors.yaml`).
- Whoever controls a machine controls the names of the pods on it, and programs that run on the machine itself, outside any pod, are let in,
  because Kubernetes' own health checks come from there. The mesh keeps a broken service away from the others, not a broken machine.
