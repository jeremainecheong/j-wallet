"""The whole system on one page."""

from kit import Drawing

ALT = (
    "The services of jwallet. Customers, shops and staff use the website, which asks edge_api over GraphQL; a shop's own server uses its "
    "REST API. edge_api passes everything to core over gRPC. Core is the only service that moves money, and writes to CockroachDB. "
    "orchestrator runs long work on Temporal, and stripe_bridge is the only service that calls Stripe. Committed changes flow from the "
    "database to Kafka, and from there to shops as webhooks and to people as emails. The Python services only read the books."
)


def draw(theme):
    d = Drawing(1200, 1000, theme, ALT)

    def card(x, y, w, h, icon, name, what, tag=None, dash=None):
        d.box(x, y, w, h, dash=dash)
        d.icon(icon, x + 20, y + 20, 26)
        d.text(x + 58, y + 40, name, 21, 600)
        if tag:
            d.text(x + w - 20, y + 39, tag, 15, 500, "faint", "end")
        d.lines(x + 20, y + 72, what, 16.5, 1.38, ink="soft")

    def person(x, w, icon, name, what):
        d.box(x, 40, w, 66, r=33, fill="wash", rim=None)
        d.icon(icon, x + 24, 60, 26)
        d.text(x + 62, 68, name, 18, 600)
        d.text(x + 62, 90, what, 15, 400, "soft")

    person(40, 226, "UserRound", "Customers", "wallet, checkout")
    person(281, 226, "Store", "Shops", "dashboard, till")
    person(522, 226, "Eye", "Staff", "operations")
    person(810, 350, "Monitor", "A shop's own server", "client libraries, plugin")

    for x in (153, 394, 635):
        d.arrow((x, 106), (x, 150))
    card(40, 150, 708, 92, "Browser", "web", ["The wallet, checkout, online stores, the till, the dashboard, the console, the docs"], "Next.js")
    d.arrow((394, 242), (394, 308))
    d.note(394, 274, "GraphQL, and REST for the dashboard")
    d.arrow((985, 106), (985, 308))
    d.note(985, 208, "REST")

    card(40, 308, 1120, 92, "Lock", "edge_api", ["The front door: who is asking, what they may do, how often. It holds no money state."], "Rails, Redis for rate limits")
    d.arrow((394, 400), (394, 460))
    d.note(394, 429, "gRPC")
    d.arrow((985, 400), (985, 460))
    d.note(985, 429, "starts the work")

    # core
    d.box(40, 460, 708, 236, r=18, fill="solid", rim="solid_rim")
    d.art("scale", 560, 482, 164, "on_solid")
    d.text(68, 512, "core", 30, 700, "on_solid")
    d.lines(68, 546, ["The only service that decides and moves money.", "Every movement is a journal that adds up to zero."], 17.5, 1.42, ink="on_solid_soft")
    x, y = 68, 598
    for name in ["Ledger", "Orders", "Payments", "Payouts", "Wallet", "Rewards", "Refunds", "Disputes", "Fraud checks"]:
        w = d.measure(name, 15, 500) + 26
        if x + w > 540:
            x, y = 68, y + 40
        d.box(x, y, w, 31, r=15.5, fill="chip", rim=None)
        d.text(x + 13, y + 20.5, name, 15, 500, "on_solid")
        x += w + 8
    d.text(728 - 20, 678, "Ruby", 15, 500, "on_solid_soft", "end")

    card(810, 460, 350, 108, "Repeat", "orchestrator", ["Work that takes time, resumed", "after any failure"], "Temporal")
    d.arrow((810, 510), (748, 510), both=True)
    d.arrow((985, 568), (985, 588))
    card(810, 588, 350, 108, "CreditCard", "stripe_bridge", ["The only service that calls Stripe,", "and hears what it reports"], "Ruby")

    # data
    d.arrow((217, 696), (217, 758))
    d.note(217, 726, "one transaction")
    d.arrow((985, 696), (985, 758), both=True)
    d.note(985, 726, "calls, webhooks")
    card(40, 758, 354, 92, "Layers", "CockroachDB", ["The books, and everything else"], "SQL")
    d.arrow((394, 804), (456, 804))
    card(456, 758, 292, 92, "Activity", "Kafka", ["Every committed change"], "changefeed")
    card(810, 758, 350, 92, "Landmark", "Stripe", ["Cards and banks. Test mode only"], "outside", dash="6 5")

    d.arrow((217, 878), (217, 850), ink="line")
    d.arrow((602, 850), (602, 878))
    d.box(40, 878, 354, 84)
    d.icon("Search", 60, 898, 26)
    d.text(98, 917, "recon, monitor", 20, 600)
    d.text(374, 916, "Python", 15, 500, "faint", "end")
    d.text(60, 946, "Check the books, never change them", 16, 400, "soft")
    d.box(456, 878, 704, 84)
    d.icon("Webhook", 476, 898, 26)
    d.text(514, 917, "webhook_dispatcher, mailer", 20, 600)
    d.text(1140, 916, "Karafka", 15, 500, "faint", "end")
    d.text(476, 946, "Signed webhooks to shops, emails and notifications to people, retried until they arrive", 16, 400, "soft")
    return d
