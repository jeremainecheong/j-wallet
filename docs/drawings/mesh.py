"""Services prove who they are, and what they say to each other is encrypted."""

from tech import Diagram

ALT = (
    "The service mesh on Kubernetes. Every service has a name that a certificate proves. Istio's ztunnel, one small proxy per machine, encrypts every "
    "connection between them: Traefik to web, web to edge_api, edge_api to core, core to CockroachDB, and the same for Kafka, Redis and Temporal. "
    "Istiod gives out the certificates and the list of who may call whom. A pod that is not on the list for a service is refused, and so is a "
    "connection without a certificate. Of 1,353 connections tried, the 90 allowed ones worked and 1,263 were refused."
)


def draw(theme):
    d = Diagram(1290, 660, theme, ALT)
    d.group(26, 34, 1238, 440, "Kubernetes: nothing that is not encrypted is accepted", "good", "kubernetes")
    row = 180
    traefik = d.node(110, row, "traefik", "Traefik", "from outside")
    web = d.node(340, row, "nextjs", "web")
    edge = d.node(570, row, "rails", "edge_api")
    core = d.node(800, row, "ruby", "core", ["also asks for", "the caller's token"], rim="app")
    db = d.node(1090, row, "cockroach", "CockroachDB", rim="data")
    for a, b in ((traefik, web), (web, edge), (edge, core)):
        d.wire(a.R, b.L, ink="good", label="mTLS", width=2.4)
    d.wire(core.R, db.L, ink="good", label="mTLS", width=2.4)

    tunnel = d.node(800, 404, "istio", "ztunnel", ["one per machine: encrypts, checks the", "list, and never opens a request"], side=True)
    control = d.node(110, 404, "istio", "istiod", ["a certificate a day for", "every service, and the list"], side=True)
    d.wire((358, 404), tunnel.L, ink="line", dash="4 4", label=["names, and who", "may call whom"], at=(572, 404))
    thief = d.node(1090, 330, None, "a pod broken into", glyph="Eye", rim="bad")
    d.wire(thief.T, (1090, 240), ink="bad", dash="6 4", label="refused, and an alert", at=(1090, 272))
    del control

    cards = [
        ("Key", "A name, not an address", "The certificate belongs to the service's own account. An address or a label can be borrowed, this cannot."),
        ("ShieldCheck", "Tried, not assumed", "1,353 connections from every service to every port. The 90 on the list worked, 1,263 were refused."),
        ("Search", "Listened to", "Before: 1,209 database writes readable in nine seconds. After: none in 13,817 packets."),
        ("Repeat", "Broken on purpose", "Proxy killed, certificates taken away during a release: 1 of 1,089 requests sent again, no payment lost."),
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
    return d
