"""Services prove who they are, and what they say to each other is encrypted."""

from tech import Diagram

ALT = (
    "The service mesh on Kubernetes. Every service has an identity proved by a certificate. Istio's ztunnel, one small proxy per machine, encrypts every connection between services: Traefik "
    "to web, web to edge_api, edge_api to core, core to CockroachDB, and the same for Kafka, Redis and Temporal. Istiod issues the certificates and the access policy. Connections that the "
    "policy does not allow, or without a certificate, are refused. Of 1,353 connections tried, the 90 allowed ones worked and 1,263 were refused."
)


def draw(theme):
    d = Diagram(1290, 660, theme, ALT)
    d.group(26, 34, 1238, 440, "Kubernetes: unencrypted connections are refused", "good", "kubernetes")
    row = 180
    traefik = d.node(110, row, "traefik", "Traefik", "from outside")
    web = d.node(340, row, "nextjs", "web")
    edge = d.node(570, row, "rails", "edge_api")
    core = d.node(800, row, "ruby", "core", ["also checks", "the caller's token"], rim="app")
    db = d.node(1090, row, "cockroach", "CockroachDB", rim="data")
    for a, b in ((traefik, web), (web, edge), (edge, core)):
        d.wire(a.R, b.L, ink="good", label="mTLS", width=2.4)
    d.wire(core.R, db.L, ink="good", label="mTLS", width=2.4)

    tunnel = d.node(800, 404, "istio", "ztunnel", ["one per machine: encrypts, enforces", "policy, does not read requests"], side=True)
    control = d.node(110, 404, "istio", "istiod", ["daily certificates and", "access policy"], side=True)
    d.wire((358, 404), tunnel.L, ink="line", dash="4 4", label=["identities and", "access policy"], at=(572, 404))
    thief = d.node(1090, 330, None, "compromised pod", glyph="Eye", rim="bad")
    d.wire(thief.T, (1090, 240), ink="bad", dash="6 4", label="blocked, with an alert", at=(1090, 272))
    del control

    cards = [
        ("Key", "Service identity", "Certificates are tied to the service account. Unlike an IP address or label, they cannot be spoofed."),
        ("ShieldCheck", "Access policy test", "1,353 connections, every service to every port. The 90 allowed ones worked, 1,263 were refused."),
        ("Search", "Traffic capture", "Before: 1,209 database writes readable in nine seconds. After: none in 13,817 packets."),
        ("Repeat", "Failure test", "Proxy killed and certificates removed during a release: 1 of 1,089 requests retried, no payment lost."),
    ]
    for i, (glyph, name, words) in enumerate(cards):
        x = 26 + i * 312.6
        d.panel(x, 494, 300, 142)
        d.icon(glyph, x + 16, 510, 26)
        d.text(x + 54, 529, name, 17, 600)
        line, out = "", []
        for word in words.split():
            if d.measure(f"{line} {word}", 15.5, 400) > 266:
                out.append(line)
                line = word
            else:
                line = f"{line} {word}".strip()
        for j, words_row in enumerate([*out, line]):
            d.text(x + 16, 563 + j * 23, words_row, 15.5, 400, "soft")
    d.key(("good", None, "encrypted connection"), ("line", "4 4", "certificates and policy"), ("bad", "6 4", "blocked connection"))
    return d
