# 0030. Service mesh with mutual TLS

Status: accepted (2027-01-01). For Kubernetes; Docker Compose, and the live demo that runs on it, are unchanged.

## Context

Customers, shops, staff and Stripe are all authenticated ([Security](security.md)). Our own services authenticated only to core,
with a token, and all traffic between them was unencrypted. A nine-second packet capture on a Kubernetes machine during payments
showed **1,209 database writes and 4,453 reads in plain text.** A compromised pod could also open a connection to the database,
Kafka or Redis, because callers were not authenticated.

TLS in every service would mean certificates, their renewal and a list of callers in Ruby, Python, TypeScript, CockroachDB, Kafka,
Redis, Postgres and Temporal, each in its own way. A service mesh does it once for all of them.

## Decision

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/mesh-dark.svg"><img src="../images/mesh-light.svg" width="100%" alt="The service mesh on Kubernetes. Every service has an identity proved by a certificate. Istio's ztunnel, one small proxy per machine, encrypts every connection between services: Traefik to web, web to edge_api, edge_api to core, core to CockroachDB, and the same for Kafka, Redis and Temporal. Istiod issues the certificates and the access policy. Connections that the policy does not allow, or without a certificate, are refused. Of 1,353 connections tried, the 90 allowed ones worked and 1,263 were refused."></picture>

**Istio in its ambient mode.** One small proxy per machine (`ztunnel`) encrypts for all pods on it. No service was changed, and no pod got a
second container.

**Every service has an identity.** Each service runs under its own service account, and the mesh issues a certificate for it,
which is rotated automatically every day. The key never leaves the machine's proxy. An identity cannot be spoofed with an IP
address or a label.

**Unencrypted connections are refused, and so are connections not on the allow list.**
[`access.yaml`](../../deploy/k8s/components/mesh/access.yaml) says who may call whom, on which port. The web server may call
edge_api and not the database. `check-mesh.py` compares the list with the services in every overlay, without a cluster, so a new
service cannot be missed.

**Core still requires its token.** The mesh verifies which service is calling; core's own permissions define which calls that
service may make. Both would have to fail before an attacker could move money. NetworkPolicies stay for the same reason.

**A layer 7 proxy only where it is needed.** Encrypting a connection does not require parsing requests. Sending 5% of the requests
to a new version does, so [`components/waypoint`](../../deploy/k8s/components/waypoint/kustomization.yaml) adds such a proxy in
front of core, edge_api and web, for overlays with canary releases.

## Verification

On a real single-machine k3s cluster, with the offline Stripe fake. `make mesh-drill` and `make mesh-kill-drill` repeat these
tests.

| | |
|---|---|
| A second packet capture, with one marker sent unencrypted and one through the mesh | the first was visible, the second was not. No SQL in 13,817 packets |
| Every service's identity, one from another namespace and one without a certificate, tried on every port of every service: 1,353 connections | 90 are allowed and worked. The other 1,263 were refused |
| Enabled on a running system by an ordinary release | 1,944 requests, none failed. All 591 payments were in the ledger |
| The proxy killed and replaced, then the certificate server taken away during a release of core, edge_api and web | 1 of 1,089 requests had to be retried. All 351 payments were in the ledger |

The last test failed at first: Kubernetes considered the new edge_api ready although it had no certificate and could not reach any
service, and removed the old one. 165 of 836 requests failed until the certificate server was back (no payment was lost). New
replicas of web, edge_api and the webhook receiver are now ready only once they can reach their dependencies.

## Cost

Latency and throughput were measured on one 4 vCPU machine that ran everything, including the database. The figures are the median
of three alternating rounds. Rounds of the same configuration differ by up to a third, so small differences are not significant.

| | no mesh | mesh | mesh and waypoint |
|---|---|---|---|
| Balance, one client, median | 6.3 ms | 8.5 ms | 10.5 ms |
| Payment, one client, median | 43 ms | 48 ms | 58 ms |
| Balances a second, eight continuous clients | 312 | 248 | 220 |
| Payments a second, eight continuous clients | 44 | 39 | 39 |

A payment makes about seven round trips to the database, and each passes the proxy twice. The 5 milliseconds are not noticeable,
but a saturated machine handles 12 to 20% less. We accept this cost for encrypted ledger traffic. The layer 7 proxy stays off
until it is needed.

Other costs:

- No licence cost. Istio is Apache 2.0, and its stable releases are free.
- About 140 MB of memory and 0.05 CPU cores on an idle machine.
- **It fails closed.** Without `ztunnel` no pod on that machine can communicate. Kubernetes restarts it within a second or two.
- Without `istiod` existing connections continue, but new pods cannot join, and certificates expire within a day. Four alerts
  cover this ([runbook](../runbooks/platform.md#meshrefused)).
- One more component to upgrade, three or four times a year: the version and its checksums are at the top of `scripts/mesh.sh`.

## Not chosen

- **Linkerd.** Simpler, and also Apache 2.0. But stable releases come only from its vendor, Buoyant, and companies of 50 people or
  more have to pay for them. The free ones are weekly "edge" builds.
- **Istio with a sidecar in every pod.** The older mode. It adds some 30 containers on a small machine, and every upgrade restarts
  every pod.
- **Cilium or WireGuard between machines.** They encrypt only between machines, and we often have one. They identify IP addresses,
  not services.
- **TLS in each service, with cert-manager.** Eight different configurations to maintain. It would also work without Kubernetes,
  which is not needed yet.

## Consequences

- A new service that listens needs a rule, and a new call needs its caller added. A missing rule causes a refused connection and
  an alert, and is usually caught by a check first.
- *Removing* a caller from the list belongs in the release after the one that stops calling, because old replicas still call
  during a release.
- Traefik is in the mesh too, so external traffic is encrypted from there on. `kubectl port-forward` still works, because it
  enters the pod itself.
- On a developer's kind cluster a few ports accept unencrypted connections from the laptop (`overlays/kind-sandbox/doors.yaml`).
- Whoever controls a machine controls the identities of the pods on it. Programs that run on the machine itself, outside any pod,
  are allowed, because Kubernetes' health checks come from there. The mesh contains a compromised service, not a compromised
  machine.
