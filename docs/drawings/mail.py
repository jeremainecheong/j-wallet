"""How an email or notification is queued and sent."""

from kit import Drawing

ALT = (
    "Two ways into one queue. Core queues sign-in codes and invites itself, inside the transaction they belong to. Everything about money "
    "comes from Kafka through the consumer. Both write a row to integration.emails, which bin/sender claims and sends to the demo inbox, Resend or SMTP."
)


def draw(theme):
    d = Drawing(1200, 330, theme, ALT)

    def card(x, y, w, icon, name, rows, main=False):
        d.box(x, y, w, 110, fill="solid" if main else "card", rim="solid_rim" if main else "rim")
        d.icon(icon, x + 20, y + 20, 26, "on_solid" if main else "ink")
        d.text(x + 58, y + 40, name, 18, 600, "on_solid" if main else "ink")
        d.lines(x + 20, y + 71, rows, 15.5, ink="on_solid_soft" if main else "soft")

    card(40, 40, 330, "Lock", "Mailer.enqueue in core", ["Codes, invites, security: queued with", "the change they are about"])
    card(40, 180, 330, "Activity", "The consumer", ["Reads events from Kafka: receipts,", "refunds, transfers, payouts"])
    card(460, 110, 280, "Layers", "integration.emails", ["One row per dedupe_key,", "so one email"], main=True)
    card(810, 110, 160, "Send", "bin/sender", ["Codes first,", "with retries"])
    for y, name in ((72, "Demo inbox"), (147, "Resend"), (222, "SMTP")):
        d.box(1032, y, 128, 36, r=18, fill="wash", rim=None)
        d.text(1096, y + 24, name, 15.5, 600, "ink", "middle")
        points = [(970, 165), (1032, 165)] if y == 147 else [(970, 165), (1001, 165), (1001, y + 18), (1032, y + 18)]
        d.arrow(*points)
    d.arrow((370, 95), (415, 95), (415, 150), (460, 150))
    d.arrow((370, 235), (415, 235), (415, 180), (460, 180))
    d.arrow((740, 165), (810, 165))
    return d
