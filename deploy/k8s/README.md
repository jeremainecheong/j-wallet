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
  components/mesh/         encrypts what services say to each other and decides who may call whom (Istio)
  components/vault/        gives every pod a database user of its own that lasts an hour, and makes the database ask for it
  components/waypoint/     a proxy that reads requests, for overlays that send a share of them to a new version
  components/canary/       releases that start with 5% of the traffic, see below
  components/observability/  Grafana, Prometheus, Alertmanager, Loki, Tempo, Pyroscope, Alloy and the money monitor (k3s)
  components/fraud-watch/  Flink, looking for fraud across payments (docs/architecture/0028-fraud-across-payments.md)
  components/copies/       three database servers and at least two copies of what customers would miss
  components/autoscale/    more workers while their queues are long (KEDA)
  components/lake/         the data lake: Spark with Iceberg and its storage (docs/architecture/0040-a-lake-for-all-of-history.md)
  overlays/kind-sandbox/   NodePorts for kind, Stripe sandbox
  overlays/kind/           kind-sandbox with the offline Stripe fake instead (the default, used by CI)
  overlays/k3s/            Traefik Ingress on *.jwallet.localhost for single-node k3s
  overlays/k3s-autoscale/  k3s with components/autoscale
  overlays/k3s-canary/     k3s with gradual releases and the offline Stripe fake, for test/recovery/canary_drill.sh
  overlays/k3s-everything/ k3s-canary with components/autoscale, fraud-watch and lake too, for test/recovery/everything_drill.sh
  overlays/k3s-aws/        the EC2 demo box, on top of overlays/k3s (owned by deploy/aws)
  overlays/public/         that box on the internet: HTTPS, one host name, internal pages left out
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

## How it fits together

- **Bring-up order.** `up.sh` applies the overlay, waits for the data stores, runs `migrate.sh`
  (`db/migrate.sh` through `kubectl exec` into `cockroach-0`, then seeds and changefeeds, all idempotent),
  then restarts the service roles so none is left in crash back-off from starting before the schema,
  and finally creates the Temporal schedules (`orchestrator bin/schedules`).
- **Releases.** On the AWS box `release.sh` replaces `up.sh`: every release has its own image tag, is recorded
  in the cluster, and can be put back (`deploy/aws/README.md`). With `components/canary` it goes to a few customers first.
- **Config.** `base/kustomization.yaml` generates the `jwallet-config` ConfigMap with the same variable
  names as `.env.example`, pointing at in-cluster service names. Every role loads it with `envFrom`.
- **Secrets.** One per service (`jwallet-core`, `jwallet-edge-api`, `jwallet-orchestrator`, `jwallet-web`,
  `jwallet-mail`, `jwallet-stripe`), so a pod holds only what it uses and the Stripe key reaches only the bridge and recon.
  `scripts/secrets.sh` creates them: Stripe sandbox keys come from an env file, everything else is generated
  once and kept. It refuses live keys.
- **Calls to core.** Core moves the money, so it refuses any gRPC call without a caller token
  (`CORE_TOKEN_*`), and each caller may use only the methods listed for it in
  `ruby/core/lib/jwallet/core/caller_permissions.rb`. A NetworkPolicy also limits who can reach the port.
  The mesh is a third lock (below). To replace a token, set `new,old` on core and the caller, restart both, then drop the old one.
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

## The mesh

<picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/mesh-dark.svg"><img src="../../docs/images/mesh-light.svg" width="100%" alt="The service mesh on Kubernetes. Every service has a name that a certificate proves. Istio&#x27;s ztunnel, one small proxy per machine, encrypts every connection between them: Traefik to web, web to edge_api, edge_api to core, core to CockroachDB, and the same for Kafka, Redis and Temporal. Istiod gives out the certificates and the list of who may call whom. A pod that is not on the list for a service is refused, and so is a connection without a certificate. Of 1,353 connections tried, the 90 allowed ones worked and 1,263 were refused."></picture>

Every overlay includes `components/mesh`. `up.sh` and `release.sh` install Istio first (`scripts/mesh.sh`: fixed versions, checked against their
checksums, kept in `~/.cache/jwallet`). Why, and what it costs: [ADR 0030](../../docs/architecture/0030-services-prove-who-they-are.md).

- **A new service that listens** needs a policy in `components/mesh/access.yaml`, and **a new call** needs its caller added there. Then run
  `scripts/check-mesh.py`, which looks at every overlay without a cluster.
- **Taking a caller away** belongs in the release after the one that stops calling: during a release the old copies still do.
- **Something cannot connect?** `kubectl -n istio-system logs daemonset/ztunnel | grep -E 'rejection|error'` names both sides.
- **The first release with the mesh** on a running cluster asks nothing of anybody until every service has been replaced, and then switches
  the rules on. Rolling back to a release from before the mesh takes the namespace out of it again.
- **Upgrading Istio:** change the version and checksums at the top of `scripts/mesh.sh`, release, then run both drills. One minor version at a time.
- `make mesh-drill` tries every connection there is and listens on the machine's network; `make mesh-kill-drill` breaks the mesh while people pay.

`components/waypoint` is for splitting traffic. Point an `HTTPRoute` (edge-api, web) or `GRPCRoute` (core) at the Service, with weights. It
adds one hop, and while its proxy is gone those three cannot be called, so it runs twice.

## Database logins

Every overlay includes `components/vault`. CockroachDB asks everybody for a password, and Vault makes one for each pod, with a database user of its
own, that lasts an hour. Services fetch the next one halfway through, by themselves. `up.sh` and `release.sh` set Vault up. Why, and what
happens when it is away: [ADR 0039](../../docs/architecture/0039-database-logins-that-expire.md).

- **A new service that uses the database** needs a line in `components/vault/logins.txt` (which database role it has), its name in the list in
  `components/vault/kustomization.yaml`, and to be let through to `vault` in `components/mesh/access.yaml`. `scripts/check-mesh.py` says what is missing.
- **Looking into the database yourself.** `scripts/vault.sh login` prints an address that is good for an hour and reads what staff may read, and
  works for the console too, which is now `https`. As root, for repairs: `kubectl -n jwallet exec -it cockroach-0 -- ./cockroach sql`.
- **Somebody has a login they should not have?** `scripts/vault.sh cut core` ends every login of core at once, with the connections made with it. Its pods
  get new ones within a second or two.
- **The first release with Vault** on a running cluster needs `scripts/secrets.sh` first, for the certificates of the database. The database lets the old
  services in without a password until all are replaced, and then stops. Rolling back to a release from before Vault opens that door again.
- **Lost Vault, or restored the database from a backup?** `scripts/vault.sh setup`. Nothing in Vault is worth a backup.
- `make login-drill` tries all of it on one machine with Docker; `make login-cluster-drill` on a cluster, while people pay.

## Several copies

<picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/copies-dark.svg"><img src="../../docs/images/copies-light.svg" width="100%" alt="Running several copies on Kubernetes. A load balancer spreads visitors over two to four copies of web, edge_api and core, which Kubernetes adds when their processors pass 600 millicores. edge_api finds every copy of core through a headless service and takes turns. Core knows three CockroachDB servers, each on its own machine; every row is on all three and a commit needs two, so losing one loses nothing."></picture>

`components/copies` runs three database servers and at least two copies of every service that customers would
miss, more when they are busy, spread over the machines. Add it to an overlay's `components`, as
`overlays/kind-copies` does. What losing a copy then costs is measured in [docs/scorecard.md](../../docs/scorecard.md).

Before you use it for real:

- **Three machines.** On fewer it runs, but a machine takes several copies with it.
- **A licence key.** Three database servers need a free CockroachDB key within seven days
  ([ADR 0002](../../docs/architecture/0002-outbox-via-changefeeds.md)).
- **Moving an existing single server.** Kubernetes cannot change its StatefulSet in place. Take a backup, then
  `kubectl -n jwallet delete statefulset cockroach` (its volume stays) and deploy: the first server
  starts on the old volume and the other two copy its data. This stops the database for about a minute, once, and has
  not been rehearsed. Restoring the backup into a new cluster (`scripts/backup.sh restore`) is the tested way.

Kafka, Redis, ClickHouse and Temporal stay at one copy. Without ClickHouse, reports come from CockroachDB.

**Checks.** Readiness only asks whether the port is open, and liveness whether the process is stuck. Neither asks
something that waits for the database, because a pause there would take away every copy at once. Only when a copy of web, edge-api or
stripe-bridge starts is it asked, until it says yes once, whether it reaches what it needs. Until then the old copy stays.

## Workers that follow their queues

`components/autoscale` adds webhook and email workers while their queues are long, and takes them away again. Which, how many and why:
[ADR 0036](../../docs/architecture/0036-workers-follow-their-queues.md). What it gains: [scorecard](../../docs/scorecard.md#workers-that-follow-their-queues).

```sh
deploy/k8s/scripts/install-keda.sh   # once per cluster; again to upgrade, after changing the version and checksum in it
deploy/k8s/scripts/up.sh k3s-autoscale
kubectl -n jwallet get hpa           # what waits for each worker, and how many workers there are
make queue-drill                     # on a test cluster: a rush of sales
```

- **In your own overlay**, add it to `components`. For the alert and the dashboard row, copy what `overlays/k3s-autoscale` does with Prometheus.
- **Together with `components/copies`**, put it after that one. It then decides how many there are, so ask for two at least:
  ```yaml
  patches:
    - target: { kind: ScaledObject }
      patch: '[{ op: replace, path: /spec/minReplicaCount, value: 2 }]'
  ```
- **To hold a worker at a number** for a while: `kubectl -n jwallet annotate scaledobject webhook-delivery autoscaling.keda.sh/paused-replicas=3`,
  and the same with `paused-replicas-` at the end to let go.
- **Topics.** `migrate.sh` splits the payment and ledger topics into 12 parts (`scripts/topics.sh`), because a part has one reader at a time.
  Do not raise a Kafka worker's maximum above that.
- **The first release with it** starts from one worker of each kind, whatever ran before.

## Gradual releases

With `components/canary`, a new version of `core` and `edge-api` gets 5% of the requests, then 25%, then half, then all. Before each
step [Prometheus compares it with the old version](../../observability/prometheus/rules/releases.yml). Worse, and the old one has
everything back within seconds. `web` is checked and then switched at once. Why it works this way:
[0038](../../docs/architecture/0038-new-versions-prove-themselves.md).

It needs `components/mesh`, `components/waypoint` and `components/observability`, and once per cluster:

```sh
deploy/k8s/scripts/install-argo-rollouts.sh      # the kinds Rollout, AnalysisTemplate and so on; the controller is in the component
```

Add the component last in an overlay, as `overlays/k3s-canary` does. The first release turns the three Deployments into Rollouts while
they serve; releasing an overlay without the component turns them back. Then:

```sh
deploy/k8s/scripts/release.sh deploy k3s-canary v42   # follows it to the end; run it again if it was cut off
deploy/k8s/scripts/release.sh status                  # who gets how much, and what speaks against the new version
deploy/k8s/scripts/release.sh promote core            # go on when it was too quiet to judge
deploy/k8s/scripts/release.sh abort core              # the old version takes over at once
SKIP_CANARY=1 deploy/k8s/scripts/release.sh deploy k3s-canary v43   # everybody now, for a fix that cannot wait
```

`release.sh` only watches. If it dies, Argo carries on. Going back to the version before skips the steps, because that one has been live.
For these three services use `kubectl get rollout` where you would use `deployment`.

Argo's controller runs in our namespace and can change nothing outside it. It cannot read our Secrets.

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
