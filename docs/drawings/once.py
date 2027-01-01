"""Every hop may be repeated, and none of them has a second effect."""

from tech import Diagram

ALT = (
    "Idempotency at every step. The shop's request carries an Idempotency-Key, committed with its effect. The Temporal workflow is named after the attempt, so it starts once. Stripe gets a "
    "key made from the attempt. Stripe's events are stored by ID. Kafka consumers record event IDs and skip duplicates. Webhook deliveries and emails have one row for each key."
)


def draw(theme):
    d = Diagram(1290, 330, theme, ALT)
    hops = [
        ("rails", None, "Request", "Idempotency-Key", ["one row, committed", "with its effect"]),
        ("temporal", None, "Workflow", "card-payment-<id>", ["a repeated ID", "is not started again"]),
        ("stripe", None, "Stripe call", "<attempt>:create", ["Stripe returns its", "first response"]),
        ("cockroach", None, "Stripe's event", "event id", ["stored once, then", "retried until applied"]),
        ("kafka", None, "Our event", "event_id", ["consumers skip", "duplicates"]),
        (None, "Webhook", "Webhook, email", "delivery, dedupe_key", ["one row each,", "claimed by one sender"]),
    ]
    before = None
    for i, (logo, glyph, name, key, rows) in enumerate(hops):
        x = 116 + i * 212
        node = d.node(x, 80, logo, name, glyph=glyph)
        w = d.measure(key, 15, 600) + 24
        d.box(x - w / 2, 160, w, 32, r=6, fill="panel", rim="sync", width=1.3)
        d.text(x, 181, key, 15, 600, "sync", "middle")
        for j, row in enumerate(rows):
            d.text(x, 224 + j * 21, row, 15.5, 400, "soft", "middle")
        if before:
            d.wire(before.R, node.L, ink="line")
        before = node
    d.text(645, 294, "Lost responses, duplicate requests, late deliveries and restarts all have one effect. Tested by make fuzz and the chaos tests", 15.5, 500, "ink", "middle")
    return d
