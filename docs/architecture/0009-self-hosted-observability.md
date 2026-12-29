# 0009. Self-hosted observability, and money is watched from the database

Status: accepted (2026-12-29)

## Decision

- Grafana, Prometheus, Alertmanager, Tempo, Loki and Alloy run beside the services, in Compose and in
  Kubernetes. No hosted service: no cost, and payment data stays here.
- One small gem, `jwallet-telemetry`, holds the hooks for Rack, gRPC, Temporal, Kafka and the database. We
  did not use the OpenTelemetry auto-instrumentation gems: they record more than we want near payment data.
- `jwallet-monitor` measures money problems by reading the ledger through `monitoring.*` views, with a role
  that can read nothing else and slightly stale reads that never block a payment.
- The trace context is stored in the outbox row, so a trace survives Kafka and webhook retries. It is never
  sent to Stripe, to merchants or taken from a browser.
- Alerts are about symptoms: money first, then service targets with burn rates, then the platform. Every
  alert has a runbook entry, checked by `observability/check.sh`.
- `/healthz` says only that the process is alive. A database outage must not make Kubernetes restart
  everything at once, so only `/readyz` looks at dependencies.

## Consequences

- About 700 MB more memory. `make stack` leaves it out, `make observe` adds it.
- It fails with the machine it runs on. Anything real needs an outside check that the `Watchdog` alert still
  arrives.
- We maintain the hooks when gRPC, Temporal or Karafka change.
