# Kubernetes

Kustomize manifests for running all of J-Wallet on a local kind cluster or on single-node k3s. No EKS
and no managed AWS services: the AWS demo box runs k3s on one EC2 instance (see `deploy/aws`).

```
deploy/k8s/
  kind-cluster.yaml        kind cluster with the same localhost ports as Compose
  base/                    namespace jwallet, shared config, data stores and service roles
    infra/                 cockroach, kafka (KRaft), kafka-ui, redis, temporal-postgres, temporal, temporal-ui
    apps/<role>/           one Deployment (and Service if it listens) per service role
  overlays/kind/           NodePorts for kind
  overlays/k3s/            Traefik Ingress on *.jwallet.localhost for single-node k3s
  overlays/k3s-aws/        the EC2 demo box, on top of overlays/k3s (owned by deploy/aws)
  scripts/                 build-images, secrets, migrate, up, up-kind, new-role
```

## Local cluster on kind

Needs Docker, kind and kubectl. Stop Compose first (`make down`), because kind uses the same host ports.

```sh
deploy/k8s/scripts/up-kind.sh            # Stripe keys from .env, else .env.example
kind delete cluster --name jwallet       # tear down
```

Then: web http://localhost:3000, edge-api :3001, stripe-bridge webhooks :4010, Cockroach SQL :26257 and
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
  then restarts the service roles so none is left in crash back-off from starting before the schema.
- **Config.** `base/kustomization.yaml` generates the `jwallet-config` ConfigMap with the same variable
  names as `.env.example`, pointing at in-cluster service names. Every role loads it with `envFrom`.
- **Secrets.** Stripe sandbox keys live in the `jwallet-stripe` Secret, created by `scripts/secrets.sh`
  from an env file and never committed. It refuses live keys.
- **Images.** Manifests use `jwallet/<image>:dev` with `imagePullPolicy: IfNotPresent`, so nothing is pulled
  from a registry. `scripts/build-images.sh` builds them from `deploy/docker` (set `PLATFORM=linux/arm64`
  for the Graviton box). Overlays can retag with Kustomize `images:`.
- **Kafka** is one KRaft broker reachable as `kafka:19092`, the address `db/changefeeds.sql` uses.
- **Sizing.** Requests total about 1.2 CPU and 3.2 GiB, so the whole stack fits one `t4g.xlarge` with room for
  load tests.

## Service roles

| Role | Image | Listens | Probe | State |
| --- | --- | --- | --- | --- |
| core | jwallet/core | 50051 gRPC | gRPC health | running |
| orchestrator | jwallet/orchestrator | none | none | running |
| stripe-bridge | jwallet/stripe-bridge | 4010 HTTP | `/healthz` | running |
| edge-api | jwallet/edge-api | 3000 HTTP | `/up` (Rails default) | 0 replicas until it lands |
| webhook-dispatcher | jwallet/webhook-dispatcher | none (`karafka server`) | none | 0 replicas until it lands |
| recon | jwallet/python (`jwallet-recon`) | none | none | running |
| projector | jwallet/python (`jwallet-projector`) | none | none | 0 replicas until it lands |
| web | jwallet/web | 3000 HTTP | `/` | running |

When a pending role's code lands, remove its name from the zero-replica patch in
`base/apps/kustomization.yaml`; if its command or port differ from the table, change its Deployment.

## Adding a role

```sh
deploy/k8s/scripts/new-role.sh <role> <image> [port] [command...]
# e.g. new-role.sh stripe-bridge-worker jwallet/stripe-bridge:dev "" bin/worker
```

It writes `base/apps/<role>/` with the shared config, Secret, security context and resource defaults. Add
the role to `base/apps/kustomization.yaml`, add probes if it serves traffic, and if it needs a new image add
it to `scripts/build-images.sh`. CI (`.github/workflows/ci-k8s.yml`) renders every overlay, validates it
against the Kubernetes schemas, and brings the whole stack up on kind.
