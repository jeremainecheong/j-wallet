"""What it is built with, and what each thing is for."""

from tech import Diagram

ALT = "What jwallet is built with, grouped into the website, services, data and events, analysis, watching it, running it, what is added on Kubernetes, and connections to others."
GROUPS = [
    ("Website", "sync", [("nextjs", "Next.js 16", "every screen"), ("typescript", "TypeScript", "strict"), ("tailwind", "Tailwind CSS 4", "our own design")]),
    ("Services", "app", [("ruby", "Ruby 4", "moves the money"), ("rails", "Rails 8.1", "REST, GraphQL"), ("python", "Python 3.14t", "no global lock"), ("grpc", "gRPC", "387 calls"), ("graphql", "GraphQL", "for the website"), ("cedar", "Cedar", "who may what")]),
    ("Data and events", "data", [("cockroach", "CockroachDB", "ledger, outbox"), ("kafka", "Kafka 4", "one broker"), ("redis", "Redis 8", "limits, sessions"), ("temporal", "Temporal", "long work"), ("postgres", "Postgres 16", "Temporal"), ("apicurio", "Apicurio", "event shapes")]),
    ("Analysis", "event", [("clickhouse", "ClickHouse", "reports"), ("flink", "Flink 2", "live fraud"), ("spark", "Spark 4", "all of history"), ("iceberg", "Iceberg", "its tables"), ("seaweedfs", "SeaweedFS", "its files")]),
    ("Watching it", "watch", [("opentelemetry", "OpenTelemetry", "traces"), ("prometheus", "Prometheus", "metrics, alerts"), ("loki", "Loki", "logs"), ("tempo", "Tempo", "traces kept"), ("pyroscope", "Pyroscope", "busy code"), ("grafana", "Grafana", "dashboards")]),
    ("Running it", "cluster", [("docker", "Docker", "Compose"), ("kubernetes", "Kubernetes", "kind, k3s"), ("oci", "Oracle Cloud", "the live demo"), ("aws-cloud", "AWS", "ready to go"), ("opentofu", "OpenTofu", "creates AWS")]),
    ("On Kubernetes", "good", [("istio", "Istio", "encrypts, refuses"), ("vault", "Vault", "hourly logins"), ("keda", "KEDA", "adds workers"), ("argo", "Argo Rollouts", "gradual releases"), ("k3s", "k3s", "one machine")]),
    ("Connected to", "outside", [("stripe", "Stripe", "test mode"), ("resend", "Resend", "email"), ("woocommerce", "WooCommerce", "plugin"), ("xero", "Xero", "files"), ("quickbooks", "QuickBooks", "files")]),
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
