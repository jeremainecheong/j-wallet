"""The whole system on one page."""

from tech import Diagram

ALT = (
    "The architecture of jwallet. Customers, shops and staff reach the Next.js website through an HTTPS proxy; a shop's own server calls the REST "
    "API. Both end at edge_api on Rails, which keeps rate limits and sessions in Redis and calls core over gRPC. Core, in Ruby, is the only service that "
    "moves money and writes to CockroachDB. Temporal runs the long work: the orchestrator reports to core, and stripe_bridge is the only service that calls "
    "Stripe. Changefeeds publish committed changes to Kafka, whose events have fixed shapes. From there webhook_dispatcher tells shops' servers, mailer tells "
    "people, a feed fills ClickHouse for the shops' reports, and Flink looks for fraud across payments. Another process seals every entry into a signed log, and "
    "Spark and Iceberg keep all of history in a data lake. Everything is watched with OpenTelemetry, Prometheus, Loki, Tempo, Pyroscope and Grafana. "
    "On Kubernetes, Istio encrypts what services say to each other, Vault gives out database logins that last an hour, KEDA adds workers when queues grow, and Argo Rollouts releases to a few customers first."
)


def draw(theme):
    d = Diagram(1290, 1150, theme, ALT)
    d.group(148, 34, 990, 1066, "jwallet: containers, on Docker Compose or Kubernetes", "docker", "docker")
    d.group(322, 82, 478, 704, "Services", "app", glyph="Layers", dash="7 5")
    d.group(816, 82, 306, 704, "Data and events", "data", glyph="Activity", dash="7 5")

    people = [
        d.node(72, 180, None, "Customers", ["wallet,", "checkout"], glyph="UserRound"),
        d.node(72, 330, None, "Shops, staff", ["till,", "dashboard"], glyph="Store"),
        d.node(72, 480, None, "Shop's server", ["SDKs,", "WooCommerce"], glyph="Monitor", badge="woocommerce"),
    ]
    door = d.node(236, 330, "caddy", "HTTPS proxy", ["Caddy, or", "Traefik on", "Kubernetes"])
    web = d.node(398, 180, "nextjs", "web", ["Next.js 16", "TypeScript"])
    edge = d.node(560, 330, "rails", "edge_api", ["Rails 8.1", "sessions, limits"])
    redis = d.node(560, 150, "redis", "Redis", side=True)
    core = d.node(728, 330, "ruby", "core", ["Ruby 4, moves", "the money"], size=76, rim="app")
    temporal = d.node(560, 550, "temporal", "Temporal", ["durable", "workflows"], badge="postgres")
    orchestrator = d.node(728, 550, "ruby", "orchestrator", ["sweeps,", "14 schedules"], badge="temporal")
    bridge = d.node(398, 550, "ruby", "stripe_bridge", ["calls Stripe,", "hears events"], badge="stripe")
    db = d.node(894, 330, "cockroach", "CockroachDB", ["SERIALIZABLE", "ledger, outbox"], size=76, rim="data")
    recon = d.node(868, 160, "python", "recon", side=True)
    monitor = d.node(1000, 160, "python", "monitor", side=True)
    kafka = d.node(894, 550, "kafka", "Kafka", ["fixed shapes"], badge="apicurio")
    hooks = d.node(1054, 430, "ruby", "webhook_", "dispatcher", badge="kafka")
    sealed = d.node(1054, 318, "ruby", "ledger-log", "seals the books", size=54, title_size=16.5, sub_size=14.5)
    mail = d.node(1054, 580, "ruby", "mailer", badge="kafka")
    clickhouse = d.node(866, 710, "clickhouse", "ClickHouse", "reports", size=54, title_size=16, sub_size=14.5)
    flink = d.node(958, 710, "flink", "Flink", "live fraud", size=54, title_size=16, sub_size=14.5)
    lake = d.node(1060, 710, "spark", "Data lake", "Spark, Iceberg", size=54, badge="iceberg", title_size=16, sub_size=14.5)
    stripe = d.node(72, 650, "stripe", "Stripe", ["cards, banks", "(test mode)"])
    shops = d.node(1212, 430, None, "Shops' servers", "signed webhooks", glyph="Webhook")
    inbox = d.node(1212, 580, "resend", "Email, push", ["Resend, SMTP,", "Web Push"])

    # In through the door
    d.wire(people[0].R, (165, 180), (165, 320), (door.L[0], 320), ink="sync")
    d.wire(people[1].R, door.L, ink="sync")
    d.wire(people[2].R, (165, 480), (165, 340), (door.L[0], 340), ink="sync")
    d.wire((door.R[0], 316), (308, 316), (308, 180), web.L, ink="sync", number=1)
    d.wire((door.R[0], 344), (edge.L[0], 344), ink="sync", label="REST /v1", at=(400, 344))
    d.wire(web.R, (480, 180), (480, 316), (edge.L[0], 316), ink="sync", label="GraphQL", at=(480, 262))
    d.wire(edge.T, redis.B, ink="sync", both=True)
    d.wire(edge.R, core.L, ink="sync", label="gRPC", at=(651, 330), number=2)
    d.wire(core.R, db.L, ink="sync", label="SQL", at=(822, 330), number=3)
    # Long work
    d.wire(edge.B, temporal.T, ink="sync", label="start workflow", at=(560, 472), number=4)
    d.wire(temporal.R, orchestrator.L, both=True, ink="sync", label="tasks")
    d.wire(temporal.L, bridge.R, both=True, ink="sync", label="tasks")
    d.wire(orchestrator.T, core.B, ink="sync", label="gRPC", at=(728, 468))
    d.wire(bridge.L, (300, 550), (300, 650), stripe.R, both=True, ink="outside", label=["API calls,", "signed events"], at=(208, 650))
    # Events
    d.wire(db.B, kafka.T, ink="event", label="changefeeds", number=5, at=(894, 478))
    d.wire(kafka.R, (980, 550), (980, 430), hooks.L, ink="event")
    d.wire(kafka.R, (980, 550), (980, 580), mail.L, ink="event")
    d.wire((db.R[0], 318), sealed.L, ink="event")
    d.wire(hooks.R, shops.L, ink="outside", number=6)
    d.wire(mail.R, inbox.L, ink="outside")
    d.wire((884, kafka.B[1]), (884, 646), (866, 646), clickhouse.T, ink="event")
    d.wire((904, kafka.B[1]), (904, 646), (958, 646), flink.T, ink="event", both=True)
    d.wire((db.R[0], 346), (1000, 346), (1000, 660), (1060, 660), lake.T, ink="event")
    # Readers
    d.wire((core.R[0], 354), (808, 354), (808, 710), clickhouse.L, ink="watch", dash="6 4", label="reports", at=(808, 500))
    d.wire(recon.B, (868, db.T[1]), ink="watch", dash="6 4")
    d.wire(monitor.B, (1000, 246), (916, 246), (916, db.T[1]), ink="watch", dash="6 4", label="read only", at=(1000, 246))

    d.group(164, 802, 958, 146, "Watching it: metrics, logs, traces, and profiles of Ruby and the database", "watch", glyph="Eye", dash="7 5")
    for i, (name, title, sub) in enumerate(
        [
            ("opentelemetry", "OpenTelemetry", ["a payment is", "one trace"]),
            ("prometheus", "Prometheus", ["metrics, 74", "alert rules"]),
            ("loki", "Loki", ["logs,", "masked"]),
            ("tempo", "Tempo", ["traces,", "3 days"]),
            ("pyroscope", "Pyroscope", ["which code", "is busy"]),
            ("grafana", "Grafana", ["7 dashboards"]),
        ]
    ):
        d.node((196, 388, 562, 694, 818, 984)[i], 884, name, title, sub, side=True, size=46)
    d.group(164, 962, 958, 118, "On Kubernetes as well", "cluster", "kubernetes", dash="7 5")
    for i, (name, title, sub) in enumerate(
        [
            ("istio", "Istio", ["encrypts and refuses,", "service by service"]),
            ("vault", "Vault", ["database logins that", "last an hour"]),
            ("keda", "KEDA", ["more workers when", "queues grow"]),
            ("argo", "Argo Rollouts", ["a few customers", "first"]),
        ]
    ):
        d.node(208 + i * 240, 1034, name, title, sub, side=True, size=46)
    d.legend(164, 1126, ("sync", None, "request"), ("event", None, "event"), ("watch", "6 4", "reads only"), ("outside", None, "leaves jwallet"))
    return d
