"""One card payment, from the button to the shop's server."""

from tech import Diagram

ALT = (
    "One card payment, in order. The browser sends Pay to edge_api. edge_api asks core to approve, which saves the order as APPROVED and the attempt as PENDING in CockroachDB in one "
    "transaction. edge_api starts a Temporal workflow named after the attempt. The orchestrator asks stripe_bridge to charge, and it creates a PaymentIntent at Stripe with the attempt ID as "
    "the idempotency key. The orchestrator applies the outcome in core, which writes the journal, the payment, the order as COMPLETED and an outbox event in one transaction. The customer "
    "sees Paid. A changefeed then publishes the event to Kafka, and from there it goes to the shop's server and the customer. Stripe's webhook reports the same result and has no further "
    "effect."
)
LANES = [
    ("Browser", "nextjs", 84), ("edge_api", "rails", 254), ("core", "ruby", 424), ("CockroachDB", "cockroach", 594),
    ("Temporal", "temporal", 764), ("orchestrator", "ruby", 900), ("stripe_bridge", "ruby", 1050), ("Stripe", "stripe", 1206),
]  # fmt: skip


def draw(theme):
    d = Diagram(1290, 1010, theme, ALT)
    x = {name: at for name, _, at in LANES}
    for name, logo, at in LANES:
        badge = {"orchestrator": "temporal", "stripe_bridge": "stripe"}.get(name)
        d.node(at, 64, logo, name, size=58, title_size=16.5, badge=badge, rim={"core": "app", "CockroachDB": "data"}.get(name, "tile_rim"))
        d.rule(at, 128, at, 800, "edge", 1.6, "4 6")

    def say(number, start, end, y, words, ink="sync", dash=None):
        a, b = x[start], x[end]
        way = 1 if b > a else -1
        d.arrow((a + way * 5, y), (b - way * 5, y), dash=dash, ink=ink, width=1.9)
        d.note((a + b) / 2 + (way * 6 if number else 0), y - 14, words, 15, ink, 500, "paper")
        if number:
            d.number(a, y, number)

    def box(names, y, rows, ink):
        a, b = x[names[0]] - 62, x[names[1]] + 62
        h = 16 + 21 * len(rows)
        d.box(a, y, b - a, h, r=6, fill="panel", rim=ink, width=1.5)
        for i, row in enumerate(rows):
            d.text((a + b) / 2, y + 23 + i * 21, row, 15.5, 600 if i == 0 else 400, "ink" if i == 0 else "soft", "middle")

    say(1, "Browser", "edge_api", 166, "Pay (GraphQL)")
    say(2, "edge_api", "core", 206, "Approve (gRPC)")
    box(("core", "CockroachDB"), 228, ["One SERIALIZABLE transaction", "order APPROVED, attempt PENDING"], "data")
    say(3, "edge_api", "Temporal", 330, "start workflow card-payment-<attempt>, once per attempt")
    say(4, "Temporal", "orchestrator", 372, "task")
    say(5, "orchestrator", "stripe_bridge", 412, "charge")
    say(6, "stripe_bridge", "Stripe", 452, "create, confirm", "outside")
    d.text(x["stripe_bridge"] - 14, 476, "Idempotency-Key: <attempt>:create", 14.5, 400, "soft", "end")
    say(None, "Stripe", "orchestrator", 508, "succeeded, declined or action needed", "outside", "5 4")
    say(7, "orchestrator", "core", 552, "apply the outcome (gRPC)")
    box(("core", "CockroachDB"), 574, ["One SERIALIZABLE transaction", "journal, payment, order COMPLETED,", "and the event in the outbox"], "data")
    say(8, "core", "Browser", 692, "Paid", "good")
    say(None, "Stripe", "core", 744, "Stripe's webhook reports the same result, possibly twice or earlier: no further effect", "outside", "5 4")

    d.group(22, 822, 1246, 160, "Asynchronous, from the event: cannot delay a payment", "event", glyph="Activity", dash="7 5")
    y = 908
    a = d.node(120, y, "cockroach", "Outbox row", size=54, title_size=16)
    b = d.node(330, y, "kafka", "Kafka", size=54, title_size=16)
    c = d.node(560, y, "ruby", "webhook_dispatcher", size=54, title_size=16, badge="kafka")
    e = d.node(800, y, None, "Shop's server", size=54, title_size=16, glyph="Webhook")
    f = d.node(970, y, "ruby", "mailer", size=54, title_size=16, badge="kafka")
    g = d.node(1172, y, None, "Receipt, push", size=54, title_size=16, glyph="Receipt")
    d.wire(a.R, b.L, ink="event", label="changefeed")
    d.wire(b.R, c.L, ink="event", label="by key")
    d.wire(c.R, e.L, ink="outside", label="signed")
    d.wire((b.x, b.T[1]), (b.x, 862), (f.x, 862), (f.x, f.T[1]), ink="event")
    d.wire(f.R, g.L, ink="outside", label="once")
    return d
