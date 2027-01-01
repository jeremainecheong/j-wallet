"""How an email or notification is queued and sent."""

from tech import Diagram

ALT = (
    "How emails are queued. Core queues sign-in codes and invites in the same transaction as the related change. Receipts and other payment emails come from Kafka through the consumer. Both "
    "write a row to integration.emails, which bin/sender claims and sends to the demo inbox, Resend or SMTP."
)


def draw(theme):
    d = Diagram(1290, 400, theme, ALT)
    core = d.node(122, 100, "ruby", "core", ["codes, invites: queued with", "the related change"], rim="app")
    kafka = d.node(122, 280, "kafka", "Kafka", ["receipts, refunds,", "transfers, payouts"])
    consumer = d.node(360, 280, "ruby", "mail-consumer", ["respects opt-outs"], badge="kafka")
    queue = d.node(620, 190, "cockroach", "integration.emails", ["one row per", "dedupe_key: one email"], rim="data", size=72)
    sender = d.node(880, 190, "ruby", "mail-sender", ["codes first,", "with retries"])
    d.wire(core.R, (480, 100), (480, 176), (queue.L[0], 176), ink="sync", label="same transaction", at=(320, 100))
    d.wire(kafka.R, consumer.L, ink="event")
    d.wire(consumer.R, (480, 280), (480, 204), (queue.L[0], 204), ink="event")
    d.wire(queue.R, sender.L, ink="sync", label="SKIP LOCKED")
    for y, logo, glyph, name in ((72, None, "Mail", "Demo inbox"), (190, "resend", None, "Resend"), (308, None, "Send", "SMTP")):
        node = d.node(1100, y, logo, name, glyph=glyph, side=True, size=54, title_size=16.5)
        d.wire(sender.R, *([] if y == 190 else [(1000, 190), (1000, y)]), node.L, ink="outside")
    d.key(("sync", None, "database read or write"), ("event", None, "event"), ("outside", None, "delivery"))
    return d
