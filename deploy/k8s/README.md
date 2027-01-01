# <picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/icons/landmark-dark.svg"><img src="../../docs/images/icons/landmark-light.svg" width="26" alt=""></picture> Kubernetes

Kustomize manifests for running all of jwallet on a local kind cluster or on single-node k3s. No EKS
and no managed AWS services: the AWS demo box runs k3s on one EC2 instance (see `deploy/aws`).

```
deploy/k8s/
  kind-cluster.yaml        kind cluster with the same localhost ports as Compose
  base/                    namespace jwallet, shared config, data stores and service roles
    infra/                 cockroach, clickhouse, kafka (KRaft), kafka-ui, schema-registry, redis, temporal-postgres, temporal, temporal-ui
    apps/<role>/           one Deployment (and Service if it listens) per service role
  components/test-switches/  test money and demo sign-in, for local and demo stacks only
  components/stripe-fake/  the offline Stripe fake, with every service pointed at it
  components/mesh/         encrypts traffic between services and controls which service may call which (Istio)
  components/vault/        gives every pod its own database user that expires after an hour, and makes the database require it
  components/waypoint/     a proxy that routes by request, for overlays that send a share of traffic to a new version
  components/canary/       canary releases that start with 5% of the traffic, see below
  components/observability/  Grafana, Prometheus, Alertmanager, Loki, Tempo, Pyroscope, Alloy and the money monitor (k3s)
  components/fraud-watch/  Flink, cross-payment fraud detection (docs/architecture/0028-fraud-across-payments.md)
  components/copies/       three database servers and at least two replicas of customer-facing services
  components/autoscale/    more workers while their queues are long (KEDA)
  components/lake/         the data lake: Spark with Iceberg and its storage (docs/architecture/0040-a-lake-for-all-of-history.md)
  overlays/kind-sandbox/   NodePorts for kind, Stripe sandbox
  overlays/kind/           kind-sandbox with the offline Stripe fake instead (the default, used by CI)
  overlays/k3s/            Traefik Ingress on *.jwallet.localhost for single-node k3s
  overlays/k3s-autoscale/  k3s with components/autoscale
  overlays/k3s-canary/     k3s with canary releases and the offline Stripe fake, for test/recovery/canary_drill.sh
  overlays/k3s-everything/ k3s-canary with components/autoscale, fraud-watch and lake too, for test/recovery/everything_drill.sh
  overlays/k3s-aws/        the EC2 demo box, on top of overlays/k3s (owned by deploy/aws)
  overlays/public/         the same box on the internet: HTTPS, one host name, no internal pages
  overlays/*-fake/         k3s-aws and public with the offline Stripe fake
  scripts/                 build-images, secrets, migrate, up, up-kind, release, backup, new-role, mesh, check-mesh, install-keda, install-argo-rollouts, topics, vault, db-certs
```

## Local cluster on kind

Needs Docker, kind and kubectl. Stop Compose first (`make down`), because kind uses the same host ports.

```sh
make kind                                # = deploy/k8s/scripts/up-kind.sh, offline Stripe fake on :12111
OVERLAY=kind-sandbox deploy/k8s/scripts/up-kind.sh   # Stripe sandbox, sk_test_ keys from .env
make kind-down                           # = kind delete cluster --name jwallet
```

Then: web http://localhost:3000, edge-api :3001 (`/v1`, `/graphql`), stripe-bridge webhooks :4010, Cockroach SQL :26257 and
console :8080, kafka-ui :8081, Temporal :7233 and UI :8233.

## Single-node k3s

```sh
TAG=dev deploy/k8s/scripts/build-images.sh   # then import the images into k3s (k3s ctr images import)
deploy/k8s/scripts/secrets.sh .env
deploy/k8s/scripts/up.sh k3s
```

Everything is behind Traefik on port 80 by host name: `web`, `api`, `stripe`, `temporal`, `kafka`,
`cockroach` and `grafana` `.jwallet.localhost`. `*.localhost` resolves to 127.0.0.1, so a tunnel to port 80 is enough and
no port has to be public.

The scripts use plain kubectl, so they honour `KUBECONFIG`; set `KUBE_CONTEXT` to pick a context and
`JWALLET_NAMESPACE` to change the namespace (default `jwallet`).

## Architecture

- **Startup order.** `up.sh` applies the overlay, waits for the data stores, runs `migrate.sh` (`db/migrate.sh` through
  `kubectl exec` into `cockroach-0`, then seeds and changefeeds, all idempotent), restarts the service roles so that none stays in
  crash back-off from starting before the schema, and finally creates the Temporal schedules (`orchestrator bin/schedules`).
- **Releases.** On the AWS box `release.sh` replaces `up.sh`: every release has its own image tag, is recorded in the cluster, and
  can be rolled back (`deploy/aws/README.md`). With `components/canary` it starts as a canary release.
- **Config.** `base/kustomization.yaml` generates the `jwallet-config` ConfigMap with the same variable
  names as `.env.example`, pointing at in-cluster service names. Every role loads it with `envFrom`.
- **Secrets.** One per service (`jwallet-core`, `jwallet-edge-api`, `jwallet-orchestrator`, `jwallet-web`,
  `jwallet-mail`, `jwallet-stripe`), so a pod holds only what it uses and the Stripe key reaches only the bridge and recon.
  `scripts/secrets.sh` creates them: Stripe sandbox keys come from an env file, everything else is generated
  once and kept. It refuses live keys.
- **Calls to core.** Core moves the money, so it refuses any gRPC call without a caller token (`CORE_TOKEN_*`), and each caller
  may use only the methods listed for it in `ruby/core/lib/jwallet/core/caller_permissions.rb`. A NetworkPolicy also limits who
  can reach the port. The service mesh is a third control (below). To replace a token, set `new,old` on core and the caller,
  restart both, then drop the old one.
- **Observability.** The k3s overlays include `components/observability` (see `observability/README.md`):
  about 0.4 CPU and 1 GiB of requests and 16 GiB of volumes. Every Ruby and Python role serves `/metrics`,
  `/healthz` and `/readyz` on its `metrics` port (9394), which Prometheus finds by name. Grafana's admin
  password is generated by `secrets.sh`:
  `kubectl -n jwallet get secret grafana-admin -o go-template='{{range .data}}{{base64decode .}} {{end}}'`.
  The kind overlays leave the component out to stay small.
- **Test switches.** Test money, demo sign-in and on-screen sign-in codes are off in the base. The kind and
  AWS demo overlays turn them on with `components/test-switches`; the plain `k3s` overlay does not.
- **Images.** Manifests use `jwallet/<image>:dev` with `imagePullPolicy: IfNotPresent`, so nothing is pulled
  from a registry. `scripts/build-images.sh` builds them from `deploy/docker` (set `PLATFORM=linux/arm64`
  for the Graviton box). Overlays can retag with Kustomize `images:`. `web` finds edge-api
  through `EDGE_API_URL` when it runs.
- **Kafka** is one KRaft broker reachable as `kafka:19092`, the address `db/changefeeds/*.sql` use.
- **Sizing.** Requests total about 1.5 CPU and 4 GiB, so the whole stack fits one `t4g.xlarge` with room for
  load tests.

## Service mesh

<picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/mesh-dark.svg"><img src="../../docs/images/mesh-light.svg" width="100%" alt="The service mesh on Kubernetes. Every service has an identity proved by a certificate. Istio's ztunnel, one small proxy per machine, encrypts every connection between services: Traefik to web, web to edge_api, edge_api to core, core to CockroachDB, and the same for Kafka, Redis and Temporal. Istiod issues the certificates and the access policy. Connections that the policy does not allow, or without a certificate, are refused. Of 1,353 connections tried, the 90 allowed ones worked and 1,263 were refused."></picture>

Every overlay includes `components/mesh`. `up.sh` and `release.sh` install Istio first (`scripts/mesh.sh`: pinned versions,
verified by checksum, cached in `~/.cache/jwallet`). Design and overhead: [ADR
0030](../../docs/architecture/0030-services-prove-who-they-are.md).

- **A new service that listens** needs a policy in `components/mesh/access.yaml`, and **a new call** needs its caller added there.
  Then run `scripts/check-mesh.py`, which checks every overlay without a cluster.
- **Removing a caller** belongs in the release after the one that stops calling, because the old pods still call during a release.
- **Connection refused:** `kubectl -n istio-system logs daemonset/ztunnel | grep -E 'rejection|error'` names both sides.
- **The first release with the mesh** on a running cluster allows unauthenticated connections until every service has been
  replaced, and then enforces the rules. Rolling back to a release from before the mesh removes the namespace from it.
- **Upgrading Istio:** change the version and checksums at the top of `scripts/mesh.sh`, release, then run both drills. One minor version at a time.
- `make mesh-drill` tests every possible connection and captures traffic on the machine's network; `make mesh-kill-drill` stops
  parts of the mesh during payments.

`components/waypoint` splits traffic. Point an `HTTPRoute` (edge-api, web) or `GRPCRoute` (core) at the Service, with weights. It
adds one hop, and those three services are unreachable while its proxy is down, so it runs two replicas.

## Database credentials

Every overlay includes `components/vault`. CockroachDB requires a password for every connection. Vault issues credentials for each
pod, with a separate database user that expires after an hour. Services renew them halfway through. `up.sh` and `release.sh` set
Vault up. Design, and what happens when Vault is down: [ADR 0039](../../docs/architecture/0039-database-logins-that-expire.md).

- **A new service that uses the database** needs a line in `components/vault/logins.txt` (which database role it has), its name in
  the list in `components/vault/kustomization.yaml`, and access to `vault` in `components/mesh/access.yaml`.
  `scripts/check-mesh.py` reports what is missing.
- **Manual database access.** `scripts/vault.sh login` prints a connection address that is valid for an hour with staff read
  permissions. It also works for the console, which now uses `https`. For repairs as root:
  `kubectl -n jwallet exec -it cockroach-0 -- ./cockroach sql`.
- **Leaked credentials.** `scripts/vault.sh cut core` revokes every credential of core at once and closes its connections. Its
  pods get new credentials within a second or two.
- **The first release with Vault** on a running cluster needs `scripts/secrets.sh` first, for the database certificates. The
  database accepts the old services without a password until all are replaced, and then requires one. Rolling back to a release
  from before Vault allows connections without a password again.
- **After losing Vault or restoring the database from a backup,** run `scripts/vault.sh setup`. Vault holds nothing that needs a
  backup.
- `make login-drill` tests all of this on one machine with Docker; `make login-cluster-drill` tests it on a cluster during
  payments.

## Replication

<picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/copies-dark.svg"><img src="../../docs/images/copies-light.svg" width="100%" alt="Several replicas on Kubernetes. A load balancer spreads visitors over two to four replicas of web, edge_api and core, scaled when their CPU use passes 600 millicores. edge_api finds every replica of core through a headless service and calls them round robin. Core connects to three CockroachDB servers, each on its own machine. Every row is on all three and a commit needs two, so losing one server loses no data."></picture>

`components/copies` runs three database servers and at least two replicas of every customer-facing service, with more under load,
spread over the machines. Add it to an overlay's `components`, as `overlays/kind-copies` does. The effect of losing a replica is
measured in [docs/scorecard.md](../../docs/scorecard.md).

Before production use:

- **Three machines.** It runs on fewer, but then losing one machine loses several replicas.
- **A licence key.** Three database servers need a free CockroachDB key within seven days
  ([ADR 0002](../../docs/architecture/0002-outbox-via-changefeeds.md)).
- **Moving an existing single server.** Kubernetes cannot change its StatefulSet in place. Take a backup, then
  `kubectl -n jwallet delete statefulset cockroach` (its volume stays) and deploy: the first server starts on the old volume and
  the other two replicate its data. This stops the database for about a minute, once, and has not been tested. Restoring the
  backup into a new cluster (`scripts/backup.sh restore`) is the tested method.

Kafka, Redis, ClickHouse and Temporal run as a single replica. Without ClickHouse, reports come from CockroachDB.

**Probes.** Readiness only checks that the port is open, and liveness that the process is not stuck. Neither depends on the
database, because a database pause would then remove every replica at once. Only the startup probe of web, edge-api and
stripe-bridge checks, until it succeeds once, that the pod can reach its dependencies. Until then the old pod stays.

## Autoscaling workers

`components/autoscale` adds webhook and email workers while their queues are long, and removes them afterwards. Which workers, the
limits and the reasons: [ADR 0036](../../docs/architecture/0036-workers-follow-their-queues.md). Results:
[scorecard](../../docs/scorecard.md#autoscaling-workers).

```sh
deploy/k8s/scripts/install-keda.sh   # once per cluster; again to upgrade, after changing the version and checksum in it
deploy/k8s/scripts/up.sh k3s-autoscale
kubectl -n jwallet get hpa           # queue length and number of workers
make queue-drill                     # on a test cluster: a sudden increase in sales
```

- **In your own overlay**, add it to `components`. For the alert and the dashboard row, copy the Prometheus settings from
  `overlays/k3s-autoscale`.
- **With `components/copies`**, list it after that component. It then controls the number of replicas, so set a minimum of two:
  ```yaml
  patches:
    - target: { kind: ScaledObject }
      patch: '[{ op: replace, path: /spec/minReplicaCount, value: 2 }]'
  ```
- **To pin the number of workers** temporarily:
  `kubectl -n jwallet annotate scaledobject webhook-delivery autoscaling.keda.sh/paused-replicas=3`, and the same with
  `paused-replicas-` at the end to remove it.
- **Topics.** `migrate.sh` splits the payment and ledger topics into 12 partitions (`scripts/topics.sh`), because each partition
  has one consumer at a time. Do not set a Kafka worker's maximum above that.
- **The first release with it** starts with one worker of each kind, whatever ran before.

## Canary releases

With `components/canary`, a new version of `core` and `edge-api` gets 5% of the requests, then 25%, then half, then all of them.
Before each step [Prometheus compares it with the old version](../../observability/prometheus/rules/releases.yml). If the new
version is worse, all traffic returns to the old one within seconds. `web` is checked and then switched in one step. Design:
[0038](../../docs/architecture/0038-new-versions-prove-themselves.md).

It needs `components/mesh`, `components/waypoint` and `components/observability`, and once per cluster:

```sh
deploy/k8s/scripts/install-argo-rollouts.sh      # the kinds Rollout, AnalysisTemplate and so on; the controller is in the component
```

Add the component last in an overlay, as `overlays/k3s-canary` does. The first release converts the three Deployments to Rollouts
without downtime; releasing an overlay without the component converts them back. Then:

```sh
deploy/k8s/scripts/release.sh deploy k3s-canary v42   # follows it to the end; run it again if interrupted
deploy/k8s/scripts/release.sh status                  # traffic split, and any failed checks
deploy/k8s/scripts/release.sh promote core            # continue when there was too little traffic to judge
deploy/k8s/scripts/release.sh abort core              # return all traffic to the old version at once
SKIP_CANARY=1 deploy/k8s/scripts/release.sh deploy k3s-canary v43   # skip the steps, for an urgent fix
```

`release.sh` only monitors the release. If it stops, Argo continues. A rollback to the previous version skips the steps, because
that version has already been live. For these three services use `kubectl get rollout` instead of `deployment`.

Argo's controller runs in the jwallet namespace, can change nothing outside it and cannot read the Secrets.

## Service roles

| Role | Image and command | Listens | Probe |
| --- | --- | --- | --- |
| core | jwallet/core `bin/core` | 50051 gRPC | port 50051, `/healthz` on 9394 |
| core-settlements | jwallet/core `bin/stripe-settlements` | none | `/healthz`, `/readyz` on 9394 |
| core-ledger-log | jwallet/core `bin/ledger-log` | none | `/healthz`, `/readyz` on 9394 |
| core-reports-feed | jwallet/core `bin/reports-feed` | none | `/healthz`, `/readyz` on 9394 |
| orchestrator | jwallet/orchestrator `bin/worker` | none | `/healthz`, `/readyz` on 9394 |
| stripe-bridge | jwallet/stripe-bridge `puma config.ru` | 4010 HTTP | `/healthz` |
| stripe-bridge-worker | jwallet/stripe-bridge `bin/worker` | none | `/healthz`, `/readyz` on 9394 |
| stripe-bridge-sweeper | jwallet/stripe-bridge `bin/sweeper` | none | `/healthz`, `/readyz` on 9394 |
| edge-api | jwallet/edge-api `bin/rails server` (production) | 3001 HTTP | port 3001, `/healthz` on 9394 |
| webhook-dispatcher | jwallet/webhook-dispatcher `karafka server` | none | `/healthz`, `/readyz` on 9394 |
| webhook-delivery | jwallet/webhook-dispatcher `bundle exec bin/deliver` | none | `/healthz`, `/readyz` on 9394 |
| mail-consumer | jwallet/mailer `karafka server` | none | `/healthz`, `/readyz` on 9394 |
| mail-sender | jwallet/mailer `bundle exec bin/sender` | none | `/healthz`, `/readyz` on 9394 |
| recon | jwallet/python `jwallet-recon` | none | `/healthz`, `/readyz` on 9394 |
| web | jwallet/web `npm start` | 3000 HTTP | `/` |

## Adding a role

```sh
deploy/k8s/scripts/new-role.sh <role> <image> [port] [command...]
# e.g. new-role.sh stripe-bridge-sweeper jwallet/stripe-bridge:dev "" bin/sweeper
```

It writes `base/apps/<role>/` with the shared config, Secret, security context and resource defaults. Add
the role to `base/apps/kustomization.yaml`, add probes if it serves traffic, and if it needs a new image add
it to `scripts/build-images.sh`. CI (`.github/workflows/ci-k8s.yml`) renders every overlay, validates it
against the Kubernetes schemas, and brings the whole stack up on kind.
