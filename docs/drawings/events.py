"""How a committed change reaches the shop's server and the customer's phone."""

from kit import Drawing

ALT = (
    "Core writes the business change and an outbox row in one transaction. A CockroachDB changefeed publishes the row to Kafka. "
    "webhook_dispatcher writes one delivery for each endpoint and sends it, signed, with up to 20 tries over about three days. mailer "
    "writes emails and notifications and sends them."
)


def draw(theme):
    d = Drawing(1200, 470, theme, ALT)
    d.box(40, 40, 290, 390, r=18, fill="solid", rim="solid_rim")
    d.text(66, 82, "One transaction in core", 19, 600, "on_solid")
    d.lines(66, 110, ["Both rows are saved,", "or neither is"], 16, ink="on_solid_soft")
    for y, icon, name, what in ((166, "Scale", "The change", "journal, payment, order"), (262, "Mail", "The outbox row", "integration.outbox")):
        d.box(62, y, 246, 80, r=12, fill="chip", rim=None)
        d.icon(icon, 80, y + 26, 28, "on_solid")
        d.text(122, y + 36, name, 17.5, 600, "on_solid")
        d.text(122, y + 60, what, 15, 400, "on_solid_soft")
    d.text(66, 384, "A crash right after", 15.5, 400, "on_solid_soft")
    d.text(66, 406, "loses nothing", 15.5, 400, "on_solid_soft")

    d.arrow((330, 302), (400, 302), (400, 235), (470, 235))
    d.box(470, 178, 190, 114)
    d.icon("Activity", 490, 198, 26)
    d.text(528, 218, "Kafka", 20, 600)
    d.lines(490, 249, ["One entity's events", "stay in order"], 15.5, ink="soft")
    d.note(400, 268, "changefeed", 15)

    d.arrow((660, 220), (697, 220), (697, 126), (734, 126))
    d.arrow((660, 250), (697, 250), (697, 344), (734, 344))

    def service(y, icon, name, rows, to, to_icon, to_what):
        d.box(734, y, 236, 172)
        d.icon(icon, 752, y + 20, 26)
        d.text(788, y + 39, name, 17.5, 600)
        d.lines(754, y + 74, rows, 15.5, 1.5, ink="soft")
        d.arrow((970, y + 86), (1012, y + 86))
        d.box(1012, y + 26, 148, 120, r=18, fill="wash", rim=None)
        d.icon(to_icon, 1070, y + 42, 32)
        d.text(1086, y + 100, to, 16.5, 600, "ink", "middle")
        d.text(1086, y + 122, to_what, 14.5, 400, "soft", "middle")

    service(40, "Webhook", "webhook_dispatcher", ["One row per endpoint", "Signed with its secret", "20 tries, about 3 days", "Can be sent again"], "The shop", "Store", "its own server")
    service(258, "Mail", "mailer", ["One row per message", "Sent once per key", "Respects what people", "chose to hear"], "People", "Phone", "email, phone")
    return d
