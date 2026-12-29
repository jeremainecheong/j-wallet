# Kubernetes

Kustomize manifests for running all of J-Wallet on a local kind cluster or on single-node k3s. No EKS
and no managed AWS services: the AWS demo box runs k3s on one EC2 instance (see `deploy/aws`).

```
deploy/k8s/
  kind-cluster.yaml        kind cluster with the same localhost ports as Compose
  base/                    namespace jwallet, shared config, data stores and service roles
    infra/                 cockroach, kafka (KRaft), kafka-ui, redis, temporal-postgres, temporal, temporal-ui
    apps/<role>/           one Deployment (and Service if it listens) per service role
  components/test-switches/  test money and demo sign-in, for local and demo stacks only
  components/stripe-fake/  the offline Stripe fake, with every service pointed at it
  overlays/kind-sandbox/   NodePorts for kind, Stripe sandbox
  overlays/kind/           kind-sandbox with the offline Stripe fake instead (the default, used by CI)
  overlays/k3s/            Traefik Ingress on *.jwallet.localhost for single-node k3s
  overlays/k3s-aws/        the EC2 demo box, on top of overlays/k3s (owned by deploy/aws)
  scripts/                 build-images, secrets, migrate, up, up-kind, new-role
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

Everything is behind Traefik on port 80 by host name: `web`, `api`, `stripe`, `temporal`, `kafka` and
`cockroach` `.jwallet.localhost`. `*.localhost` resolves to 127.0.0.1, so a tunnel to port 80 is enough and
no port has to be public.

The scripts use plain kubectl, so they honour `KUBECONFIG`; set `KUBE_CONTEXT` to pick a context and
`JWALLET_NAMESPACE` to change the namespace (default `jwallet`).

## How it fits together

- **Bring-up order.** `up.sh` applies the overlay, waits for the data stores, runs `migrate.sh`
  (`db/migrate.sh` through `kubectl exec` into `cockroach-0`, then seeds and changefeeds, all idempotent),
  then restarts the service roles so none is left in crash back-off from starting before the schema,
  and finally creates the Temporal schedules (`orchestrator bin/schedules`).
- **Config.** `base/kustomization.yaml` generates the `jwallet-config` ConfigMap with the same variable
  names as `.env.example`, pointing at in-cluster service names. Every role loads it with `envFrom`.
- **Secrets.** One per service (`jwallet-core`, `jwallet-edge-api`, `jwallet-orchestrator`, `jwallet-web`,
  `jwallet-mail`, `jwallet-stripe`), so a pod holds only what it uses and the Stripe key reaches only the bridge and recon.
  `scripts/secrets.sh` creates them: Stripe sandbox keys come from an env file, everything else is generated
  once and kept. It refuses live keys.
- **Calls to core.** Core moves the money, so it refuses any gRPC call without a caller token
  (`CORE_TOKEN_*`), and each caller may use only the methods listed for it in
  `ruby/core/lib/jwallet/core/caller_permissions.rb`. A NetworkPolicy also limits who can reach the port.
  To replace a token, set `new,old` on core and the caller, restart both, then drop the old one.
- **Test switches.** Test money, demo sign-in and on-screen sign-in codes are off in the base. The kind and
  AWS demo overlays turn them on with `components/test-switches`; the plain `k3s` overlay does not.
- **Images.** Manifests use `jwallet/<image>:dev` with `imagePullPolicy: IfNotPresent`, so nothing is pulled
  from a registry. `scripts/build-images.sh` builds them from `deploy/docker` (set `PLATFORM=linux/arm64`
  for the Graviton box). Overlays can retag with Kustomize `images:`. Next.js fixes its `/graphql` rewrite
  at build time, so `web` is built with `EDGE_API_URL=http://edge-api:3001`.
- **Kafka** is one KRaft broker reachable as `kafka:19092`, the address `db/changefeeds.sql` uses.
- **Sizing.** Requests total about 1.5 CPU and 4 GiB, so the whole stack fits one `t4g.xlarge` with room for
  load tests.

## Service roles

| Role | Image and command | Listens | Probe |
| --- | --- | --- | --- |
| core | jwallet/core `bin/core` | 50051 gRPC | gRPC health |
| core-settlements | jwallet/core `bin/stripe-settlements` | none | none |
| orchestrator | jwallet/orchestrator `bin/worker` | none | none |
| stripe-bridge | jwallet/stripe-bridge `puma config.ru` | 4010 HTTP | `/healthz` |
| stripe-bridge-worker | jwallet/stripe-bridge `bin/worker` | none | none |
| stripe-bridge-sweeper | jwallet/stripe-bridge `bin/sweeper` | none | none |
| edge-api | jwallet/edge-api `bin/rails server` (production) | 3001 HTTP | `/up` |
| webhook-dispatcher | jwallet/webhook-dispatcher `karafka server` | none | none |
| webhook-delivery | jwallet/webhook-dispatcher `bundle exec bin/deliver` | none | none |
| mail-consumer | jwallet/mailer `karafka server` | none | none |
| mail-sender | jwallet/mailer `bundle exec bin/sender` | none | none |
| recon | jwallet/python `jwallet-recon` | none | none |
| projector | jwallet/python `jwallet-projector` | none | none, 0 replicas until it lands |
| web | jwallet/web `npm start` | 3000 HTTP | `/` |

When projector's code lands, remove it from the zero-replica patch in `base/apps/kustomization.yaml`.

## Adding a role

```sh
deploy/k8s/scripts/new-role.sh <role> <image> [port] [command...]
# e.g. new-role.sh stripe-bridge-sweeper jwallet/stripe-bridge:dev "" bin/sweeper
```

It writes `base/apps/<role>/` with the shared config, Secret, security context and resource defaults. Add
the role to `base/apps/kustomization.yaml`, add probes if it serves traffic, and if it needs a new image add
it to `scripts/build-images.sh`. CI (`.github/workflows/ci-k8s.yml`) renders every overlay, validates it
against the Kubernetes schemas, and brings the whole stack up on kind.
