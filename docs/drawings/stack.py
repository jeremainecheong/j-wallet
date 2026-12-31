"""What it is built with, and what each thing is for."""

from tech import Diagram

ALT = "What jwallet is built with, grouped into the website, services, data and events, watching it, running it, and connections to others."
GROUPS = [
    ("Website", "sync", [("nextjs", "Next.js 16", "every screen"), ("typescript", "TypeScript", "strict"), ("tailwind", "Tailwind CSS 4", "our own design")]),
    ("Services", "app", [("ruby", "Ruby 4", "moves the money"), ("rails", "Rails 8.1", "REST, GraphQL"), ("python", "Python 3.14t", "no global lock"), ("grpc", "gRPC", "386 calls"), ("graphql", "GraphQL", "for the website")]),
    ("Data and events", "data", [("cockroach", "CockroachDB", "ledger, outbox"), ("kafka", "Kafka 4", "one broker"), ("flink", "Flink 2", "live fraud"), ("redis", "Redis 8", "limits, sessions"), ("temporal", "Temporal", "long work"), ("postgres", "Postgres 16", "Temporal's own")]),
    ("Watching it", "watch", [("opentelemetry", "OpenTelemetry", "traces"), ("prometheus", "Prometheus", "metrics, alerts"), ("loki", "Loki", "logs"), ("tempo", "Tempo", "traces kept"), ("grafana", "Grafana", "dashboards")]),
    ("Running it", "cluster", [("docker", "Docker", "Compose"), ("kubernetes", "Kubernetes", "kind, k3s"), ("oci", "Oracle Cloud", "the live demo"), ("aws-cloud", "AWS", "ready to go"), ("opentofu", "OpenTofu", "creates AWS")]),
    ("Connected to", "outside", [("stripe", "Stripe", "test mode"), ("resend", "Resend", "email"), ("woocommerce", "WooCommerce", "plugin"), ("xero", "Xero", "files"), ("quickbooks", "QuickBooks", "files")]),
]  # fmt: skip


def draw(theme):
    d = Diagram(1290, 652, theme, ALT)
    for i, (title, ink, rows) in enumerate(GROUPS):
        y = 24 + i * 102
        d.group(24, y, 1242, 92, "", ink, width=1.3)
        d.text(44, y + 52, title, 17, 700, ink)
        step = 212 if len(rows) < 6 else 176
        for j, (logo, name, what) in enumerate(rows):
            d.node(236 + j * step, y + 46, logo, name, what, side=True, size=52, title_size=16, sub_size=14.5)
    return d
