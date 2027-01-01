"""How a committed change reaches the shop's server and the customer's phone."""

from tech import Diagram

ALT = (
    "Core writes the business change and an outbox row in one transaction. Two CockroachDB changefeeds publish the rows to two Kafka topics, keyed "
    "so that one entity's events stay in order. webhook_dispatcher writes one delivery for each endpoint, claims it with a 60 second lease and sends it "
    "signed, with up to 20 tries over about three days. mailer writes one row for each message and sends it through Resend, SMTP or Web Push."
)


def draw(theme):
    d = Diagram(1290, 760, theme, ALT)
    core = d.node(76, 300, "ruby", "core", rim="app")
    d.group(170, 70, 250, 470, "One transaction", "data", "cockroach")
    d.panel(190, 124, 210, 104, "The change", ["ledger.journals", "payments.payments"], 15.5)
    d.panel(190, 248, 210, 124, "The outbox row", ["event_id, event_type", "topic, partition_key", "payload, traceparent"], 15.5)
    d.text(295, 424, "Both commit, or", 15.5, 400, "soft", "middle")
    d.text(295, 445, "neither does. A crash", 15.5, 400, "soft", "middle")
    d.text(295, 466, "afterwards loses nothing", 15.5, 400, "soft", "middle")
    d.wire(core.R, (164, 300), ink="sync", number=1)

    d.group(522, 180, 218, 310, "Kafka", "event", "kafka")
    for y, name, keys in ((238, "jwallet.payments.v1", "wallets, orders"), (358, "jwallet.ledger.v1", "journals")):
        d.box(538, y, 186, 100, r=6, fill="panel", rim="event", width=1.4)
        d.text(552, y + 27, name, 15.5, 600)
        for i in range(6):
            d.box(552 + i * 27, y + 40, 22, 20, r=3, fill="event", rim=None)
        d.text(552, y + 84, f"key: {'order, shop, payout' if 'pay' in name else 'wallet, customer'}", 14.5, 400, "soft")
    d.wire((420, 340), (464, 340), (464, 408), (532, 408), ink="event")
    d.wire((420, 340), (464, 340), (464, 288), (532, 288), ink="event", number=2)
    d.text(471, 262, "changefeeds", 15, 500, "event", "middle")

    d.group(790, 34, 306, 330, "webhook_dispatcher", "app", "ruby")
    take = d.node(850, 128, "ruby", "Consumer", ["one row per", "endpoint"], badge="kafka", size=54, title_size=16.5)
    send = d.node(1026, 128, "ruby", "Sender", ["32 threads,", "SKIP LOCKED"], size=54, title_size=16.5)
    d.wire(take.R, send.L, ink="event", number=3)
    for i, row in enumerate(
        [
            "60 s lease; an expired sender is ignored",
            "Signed: HMAC-SHA256, JWallet-Signature",
            "Backoff from 1 min to 6 h: 20 tries, 3 days",
            "Each shop uses at most half the threads",
            "Private addresses are blocked (SSRF)",
        ]
    ):
        d.text(806, 246 + i * 24, row, 14.5, 400, "soft")
    d.group(790, 390, 306, 260, "mailer", "app", "ruby")
    take2 = d.node(850, 484, "ruby", "Consumer", ["one row per", "key"], badge="kafka", size=54, title_size=16.5)
    send2 = d.node(1026, 484, "ruby", "Sender", ["codes first,", "with retries"], size=54, title_size=16.5)
    d.wire(take2.R, send2.L, ink="event")
    d.text(806, 606, "Sign-in codes skip Kafka: core queues", 14.5, 400, "soft")
    d.text(806, 628, "them in its own transaction", 14.5, 400, "soft")
    d.wire((740, 330), (765, 330), (765, 128), take.L, ink="event")
    d.wire((740, 330), (765, 330), (765, 484), take2.L, ink="event")
    shop = d.node(1206, 128, None, "Shop's server", ["POST, signed"], glyph="Webhook")
    push = d.node(1206, 330, None, "Phone", "Web Push", glyph="Bell")
    mail = d.node(1206, 484, "resend", "Email", ["Resend, SMTP", "or a demo inbox"])
    d.wire(send.R, shop.L, ink="outside", number=4)
    d.wire(send2.R, mail.L, ink="outside")
    d.wire((send2.R[0], 470), (1120, 470), (1120, 330), push.L, ink="outside")

    d.group(30, 566, 720, 160, "Payment to webhook delivery (median)", "good", glyph="Clock", dash="7 5")
    for y, name, seconds, ink in ((622, "Before", 16.6, "bar"), (672, "Now", 0.18, "good")):
        d.text(50, y + 18, name, 16, 600)
        w = max(seconds / 16.6 * 500, 6)
        d.box(120, y, w, 26, r=4, fill=ink, rim=None)
        d.text(120 + w + 12, y + 18, f"{seconds:g} s", 16, 600, tabular=True)
    d.key(("sync", None, "commit"), ("event", None, "event"), ("outside", None, "delivery"), ("step", None, "order of the steps"))
    return d
