# <picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/icons/activity-dark.svg"><img src="../docs/images/icons/activity-light.svg" width="26" alt=""></picture> Observability

Traces, metrics, logs, service targets and alerts for every service, on self-hosted open source tools. No
account, no outside service, nothing to pay.

```sh
make observe        # make stack, plus everything here (about 700 MB of memory)
make test-observability   # validate every config, unit-test the alerts, check dashboards and runbooks
```

| What | Where |
| --- | --- |
| Dashboards (Grafana) | http://localhost:3030, no sign-in locally |
| Metrics and rules (Prometheus) | http://localhost:9090 |
| Firing alerts (Alertmanager) | http://localhost:9093 |

On k3s the same stack is `deploy/k8s/components/observability`, at `grafana.jwallet.localhost`.

## Start here

- **Find a payment**: paste an order, payment or attempt id. Shows its trace through every service and its log lines.
- **Money**: is every cent accounted for, what is stuck, what is Stripe waiting on.
- **Services**: targets, error budgets, speed, errors and queues for each service.
- **Infrastructure**: database, Kafka, Redis and Temporal.

An alert links to its entry in [`docs/runbooks`](../docs/runbooks/README.md): what it means, what to check,
how to fix it.

## How it works

<picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/watching-dark.svg"><img src="../docs/images/watching-light.svg" width="100%" alt="Prometheus reads metrics from every service. Logs and OpenTelemetry traces go through Alloy, which hides personal data, to Loki and Tempo. The monitor, in Python, reads the books every few seconds and reports to Prometheus as well. Its 61 alert rules go to Alertmanager and on to Slack or Discord, and every alert links to a runbook. Grafana shows all of it: find a payment, money, services and infrastructure."></picture>

- **Money numbers come from the database, not from counters.** `jwallet-monitor` (Python, read-only role
  `monitor`, only the `monitoring.*` views) reads the ledger itself, so a service that forgets to count
  cannot hide a problem.
- **One payment is one trace**, from the API request through core, Temporal, the Stripe call, Kafka and the
  merchant's webhook. The trace context travels in the outbox row. Stripe and merchants never see it.
  A Stripe event starts its own trace, found by the same order and attempt id.
- **Personal data stays out.** Services log ids, never names, emails or request bodies. `Redactor` masks
  secrets, emails, phone and card numbers that slip in through error messages, and Alloy masks once more.
- **Telemetry never breaks a payment.** Traces are sent in the background and dropped when nobody listens.
  With `OTEL_EXPORTER_OTLP_ENDPOINT` unset there is no tracing at all.

## What it costs

Measured 2026-12-29 with `jwallet-loadgen` against core, five alternating runs each, everything on one 4-CPU
machine: 139 wallet transfers a second without this code, 143 with metrics and logs on (no difference beyond
noise), 128 with every trace kept as well. If those 7% matter, keep fewer traces with
`OTEL_TRACES_SAMPLER`; metrics and money checks are not affected. In the demo the traces of single payments go to the map at
`/engineering` instead ([ruby/demo](../ruby/demo/README.md#one-payment-across-the-map)).

## Settings

| Variable | Effect |
| --- | --- |
| `METRICS_PORT` | Private port with `/metrics`, `/healthz` (process alive) and `/readyz` (can do its job). Unset: off |
| `OTEL_EXPORTER_OTLP_ENDPOINT` | Where traces go. Unset: no tracing |
| `OTEL_TRACES_SAMPLER`, `_ARG` | Default keeps every trace. `parentbased_traceidratio` and `0.1` keep one in ten |
| `LOG_LEVEL` | Default `INFO` |
| `MONITOR_DATABASE_URL` | The monitor's own database login |
| `ALERTMANAGER_CONFIG` | `alertmanager.slack.yml` or `alertmanager.discord.yml` to be notified |

**To get alerts in Slack or Discord**, put the channel's incoming webhook address in
`observability/alertmanager/secrets/webhook-url` (git ignores it) and start with
`ALERTMANAGER_CONFIG=alertmanager.slack.yml make observe`. Until then alerts show in Grafana and
Alertmanager only.

**Kept for**: metrics 15 days or 4 GB, logs 7 days, traces 3 days.

## Adding to it

```ruby
Jwallet::Telemetry.logger.info(event: "payout_sent", payout_id: id)   # ids only, never personal data
Jwallet::Telemetry::Tracing.in_span("work out fees") { ... }
```

- A new service calls `Jwallet::Telemetry.setup("name")` at boot, sets `METRICS_PORT`, and is added to
  `prometheus/prometheus.compose.yml`. Kubernetes finds it by its port named `metrics`.
- Metrics live in `ruby/gems/jwallet-telemetry/lib/jwallet/telemetry/metrics.rb`. Labels must have few
  values: never an id, an amount or free text.
- Dashboards are generated: edit `grafana/build.py`, run it, commit the JSON.
- Every alert needs a `runbook_url` and a `## AlertName` heading in `docs/runbooks`. `check.sh` fails without.

## Upgrading a database that already has changefeeds

Migration `0180` adds the trace context to the outbox. A running changefeed keeps publishing the old shape,
so cancel the two outbox changefeeds and run `make changefeeds` again. Until then everything works, but a
trace stops at Kafka. Consumers ignore the events that are sent twice.
