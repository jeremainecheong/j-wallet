"""The live demo: one free server at Oracle Cloud."""

from tech import Diagram

ALT = (
    "The live demo on Oracle Cloud in Singapore. A browser resolves the server through DuckDNS and connects over HTTPS or HTTP/3. Inside a virtual cloud network with one public subnet, a "
    "security list allows only ports 22, 80 and 443. One Ubuntu server with Docker Compose runs Caddy, which has a Let's Encrypt certificate and routes /v1 to edge_api and everything else to "
    "web. Behind it run all other services, the databases and a simulated Stripe. A laptop deploys by sending the code over SSH, and the server builds the images."
)


def draw(theme):
    d = Diagram(1290, 870, theme, ALT)
    d.group(262, 34, 994, 770, "Oracle Cloud, Singapore (ap-singapore-1)", "oracle", "oci")
    d.group(284, 82, 950, 702, "Virtual cloud network  10.42.0.0/16", "vpc", "oci-vcn")
    d.group(430, 130, 786, 636, "Public subnet  10.42.0.0/24", "subnet", glyph="Lock", dash="7 5")
    d.group(452, 178, 746, 570, "Always Free server, $0: 2 Arm cores, 12 GB, Ubuntu 24.04", "box", "oci-vm")

    browser = d.node(86, 330, None, "Browser, phone", ["HTTPS and", "HTTP/3"], glyph="Monitor")
    dns = d.node(86, 150, "duckdns", "DuckDNS", "j-wallet.duckdns.org")
    laptop = d.node(86, 580, None, "Laptop", ["jw-oracle deploy", "(git archive)"], glyph="Browser")
    gateway = d.node(357, 330, "oci-igw", "Internet", ["gateway"], size=56)
    d.node(357, 170, "oci-route-table", "Route table", size=48, title_size=15.5)
    d.node(357, 580, "oci-security-list", "Security list", ["22, 80, 443", "all others blocked"], size=56)

    d.group(616, 226, 564, 506, "Docker Compose", "docker", "docker")
    caddy = d.node(533, 330, "caddy", "Caddy", ["Let's Encrypt", "certificate"])
    web = d.node(690, 312, "nextjs", "web", ":3000")
    edge = d.node(690, 470, "rails", "edge_api", ":3001")
    core = d.node(836, 470, "ruby", "core", ":50051", rim="app")
    db = d.node(980, 470, "cockroach", "CockroachDB", ":26257", rim="data")
    kafka = d.node(1112, 470, "kafka", "Kafka", "events")
    d.node(836, 312, "redis", "Redis", "limits")
    d.node(980, 312, "temporal", "Temporal", "workflows", badge="postgres")
    d.node(1112, 312, "ruby", "workers", "mail, webhooks")
    d.node(690, 632, "stripe", "stripe_fake", ["simulated Stripe,", "no API keys"])
    d.node(836, 632, None, "demo world", ["simulated shops", "and customers"], glyph="Store")
    d.node(980, 632, None, "Nightly reset", ["4 AM, restores", "the seed data"], glyph="Clock")
    d.node(1112, 632, "python", "recon, monitor", ["reconciliation,", "ledger checks"])

    d.wire(browser.T, dns.B, ink="watch", dash="6 4", label="name", number=1)
    d.wire(browser.R, gateway.L, ink="sync", label="443", number=2, at=(208, 330))
    d.wire(gateway.R, caddy.L, ink="sync", number=3)
    d.wire((caddy.R[0], 312), web.L, ink="sync", label="/*", at=(612, 312))
    d.wire((caddy.R[0], 344), (600, 344), (600, 470), edge.L, ink="sync", label="/v1", at=(600, 410))
    d.wire(web.B, edge.T, ink="sync")
    d.wire(edge.R, core.L, ink="sync", label="gRPC")
    d.wire(core.R, db.L, ink="sync", label="SQL")
    d.wire(db.R, kafka.L, ink="event")
    d.wire(laptop.R, (270, 580), (270, 708), (533, 708), (533, 660), ink="outside", label="SSH, port 22", at=(400, 708), number=4)
    d.text(533, 618, "Images are", 15.5, 400, "soft", "middle")
    d.text(533, 638, "built here", 15.5, 400, "soft", "middle")
    d.legend(284, 838, ("sync", None, "request"), ("event", None, "event"), ("watch", "6 4", "lookup"), ("outside", None, "deploy"))
    return d
