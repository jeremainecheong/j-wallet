# J-Wallet

A marketplace payments platform with a stored-value wallet. It is built to learn how a real payments
company separates orders, payment execution, a double-entry ledger, merchant balances, payouts,
disputes and reconciliation. **Stripe in sandbox mode is the only external rail. No real money moves.**

| Layer | Technology |
| --- | --- |
| Money core and every service that moves money | Ruby (gRPC `core`, Temporal `orchestrator`, `stripe_bridge`, Rails API `edge_api`, Karafka `webhook_dispatcher` and `mailer`) |
| Read-and-compute services | Free-threaded Python 3.14t (`recon`, `monitor`, `loadgen`, `stripe_fake`) |
| Frontend | Next.js (App Router, Tailwind CSS v4, shadcn/ui) |
| Data | CockroachDB, Kafka (KRaft), Redis, Temporal |
| Runtime | Docker Compose locally, kind or k3s for Kubernetes |

Architecture decisions live in [`docs/architecture/`](docs/architecture/).

## Ground rules

1. **Money is decided in Ruby only.** `core` is the single writer of balances, journals and payment state.
2. **Python never issues a financial command.** It reads the ledger and writes only the `recon` and `reporting` schemas, enforced by database roles.
3. **Nothing waits on a network call inside a database transaction.** Anything that touches Stripe runs in a Temporal activity.
4. **Idempotency, concurrency control and double-entry are three separate guarantees.** Each has its own mechanism and its own tests.

## Quick start

The whole platform, every service included, in one command. Stripe calls go to the offline Stripe fake, so
no keys are needed:

```sh
make stack                  # build and start everything (STRIPE=sandbox to use the Stripe sandbox)
make demo                   # the same, filled with fictional shops and people: open http://localhost:3000/demo
make observe                # the same, plus dashboards, alerts, logs and traces (observability/)
make stack-down
make kind                   # the same stack on a local kind cluster (deploy/k8s), make kind-down
```

Web http://localhost:3000, edge-api http://localhost:3001, Stripe fake http://localhost:12111. To work on
one service at a time, start only the infrastructure:

```sh
make up        # start CockroachDB, Kafka, Redis, Temporal and the UIs
make migrate   # create schemas, roles and tables
make seed      # platform ledger accounts and test data
make test      # run every test suite
make down
```

| UI | URL |
| --- | --- |
| CockroachDB console | http://localhost:8080 |
| Temporal UI | http://localhost:8233 |
| Kafka UI | http://localhost:8081 |
| Grafana (`make observe`) | http://localhost:3030 |

Stripe sandbox keys go in `.env` (copy `.env.example`). Never commit real keys.

## Layout

```
proto/     shared contracts (buf)              db/        SQL migrations, roles, seeds
ruby/      core, orchestrator, stripe_bridge,   python/    free-threaded recon, monitor,
           edge_api, webhook_dispatcher, mailer            loadgen, stripe_fake
web/       Next.js                              deploy/    compose, docker, k8s, aws
test/      e2e, chaos, load, contract           docs/      ADRs, diagrams, runbooks, scorecard
sdks/      TypeScript, Python, Ruby clients     examples/  a sample shop that takes payments
integrations/  the WooCommerce plugin
observability/  dashboards, alerts, service targets, log and trace collection
```
