"""What it is built with, and what each thing is for."""

from tech import Diagram

ALT = "What jwallet is built with, grouped into the website, services, data and events, analysis, observability, infrastructure, Kubernetes add-ons and integrations."
GROUPS = [
    ("Website", "sync", [("nextjs", "Next.js 16", "web app"), ("typescript", "TypeScript", "strict mode"), ("tailwind", "Tailwind CSS 4", "styling")]),
    ("Services", "app", [("ruby", "Ruby 4", "money logic"), ("rails", "Rails 8.1", "REST, GraphQL"), ("python", "Python 3.14t", "free-threaded"), ("grpc", "gRPC", "internal APIs"), ("graphql", "GraphQL", "website API"), ("cedar", "Cedar", "permissions")]),
    ("Data and events", "data", [("cockroach", "CockroachDB", "ledger, outbox"), ("kafka", "Kafka 4", "event streaming"), ("redis", "Redis 8", "limits, sessions"), ("temporal", "Temporal", "workflows"), ("postgres", "Postgres 16", "for Temporal"), ("apicurio", "Apicurio", "schema registry")]),
    ("Analysis", "event", [("clickhouse", "ClickHouse", "reports"), ("flink", "Flink 2", "fraud detection"), ("spark", "Spark 4", "batch analytics"), ("iceberg", "Iceberg", "lake tables"), ("seaweedfs", "SeaweedFS", "lake storage")]),
    ("Observability", "watch", [("opentelemetry", "OpenTelemetry", "trace collection"), ("prometheus", "Prometheus", "metrics, alerts"), ("loki", "Loki", "logs"), ("tempo", "Tempo", "trace storage"), ("pyroscope", "Pyroscope", "profiles"), ("grafana", "Grafana", "dashboards")]),
    ("Infrastructure", "cluster", [("docker", "Docker", "Compose"), ("kubernetes", "Kubernetes", "kind, k3s"), ("oci", "Oracle Cloud", "live demo"), ("aws-cloud", "AWS", "supported"), ("opentofu", "OpenTofu", "AWS setup")]),
    ("On Kubernetes", "good", [("istio", "Istio", "mutual TLS"), ("vault", "Vault", "credentials"), ("keda", "KEDA", "autoscaling"), ("argo", "Argo Rollouts", "canary releases"), ("k3s", "k3s", "lightweight cluster")]),
    ("Integrations", "outside", [("stripe", "Stripe", "test mode"), ("resend", "Resend", "email"), ("woocommerce", "WooCommerce", "plugin"), ("xero", "Xero", "export"), ("quickbooks", "QuickBooks", "export")]),
]  # fmt: skip


def draw(theme):
    d = Diagram(1290, 856, theme, ALT)
    for i, (title, ink, rows) in enumerate(GROUPS):
        y = 24 + i * 102
        d.group(24, y, 1242, 92, "", ink, width=1.3)
        d.text(44, y + 52, title, 17, 700, ink)
        step = {7: 151, 6: 176}.get(len(rows), 212)
        size, title_size, sub_size = (44, 14, 12.5) if len(rows) > 6 else (44, 16, 14.5) if len(rows) > 5 else (52, 16, 14.5)
        for j, (logo, name, what) in enumerate(rows):
            d.node(236 + j * step, y + 46, logo, name, what, side=True, size=size, title_size=title_size, sub_size=sub_size)
    return d
