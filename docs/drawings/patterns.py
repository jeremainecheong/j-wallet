"""Fraud that shows only across many payments: how it is seen, and how core hears of it."""

from tech import Diagram

ALT = (
    "Core checks every payment by itself before money moves, and keeps the check in CockroachDB. A changefeed sends checks of card payments and transfers "
    "to Kafka. Flink, in Python, remembers them by customer, network and shop, and looks for four patterns: a wave of stolen cards, money passed along, "
    "accounts taken over, and card money moved on. It saves its memory together with its place in Kafka every ten seconds. What it finds goes back through "
    "Kafka to core, about a second later, and the next check that belongs to the pattern waits for a person or is refused. If Flink stops, core goes on by itself."
)


def draw(theme):
    d = Diagram(1290, 590, theme, ALT)
    pay = d.node(84, 130, None, "A payment", "or a transfer", glyph="CreditCard")
    core = d.node(284, 130, "ruby", "core", ["checks it by itself,", "before money moves"], rim="app")
    data = d.node(284, 420, "cockroach", "CockroachDB", ["every check, and", "what was found"])
    d.wire(pay.R, core.L, ink="sync", number=1)
    d.wire((core.x - 20, core.B[1]), (core.x - 20, data.T[1]), ink="sync", label="the check", at=(236, 286), number=2)
    d.wire((core.x + 20, data.T[1]), (core.x + 20, core.B[1]), ink="good", label=["what holds now,", "once a second"], at=(362, 300), number=7)

    d.group(470, 60, 200, 460, "Kafka", "event", "kafka")
    for y, name, what in ((150, "risk-checks", "cards and transfers"), (370, "risk-findings", "one id each")):
        d.box(486, y, 168, 92, r=6, fill="panel", rim="event", width=1.4)
        d.text(500, y + 26, name, 16, 600)
        for i in range(5):
            d.box(500 + i * 28, y + 38, 23, 18, r=3, fill="event", rim=None)
        d.text(500, y + 78, what, 14.5, 400, "soft")
    d.wire((data.R[0], 404), (430, 404), (430, 196), (480, 196), ink="event", number=3)
    d.text(424, 158, "changefeed", 15, 500, "event", "middle")

    d.group(740, 60, 520, 460, "Flink, in Python", "watch", "flink")
    for i, (glyph, name, what) in enumerate(
        [
            ("CreditCard", "A wave of stolen cards", "one try at each of many shops, most declined"),
            ("Repeat", "Money passed along", "three transfers in a row within an hour each"),
            ("Lock", "Accounts taken over", "several people, new browsers, new recipients"),
            ("Wallet", "Card money moved on", "new accounts, small pieces, one person"),
        ]
    ):
        y = 116 + i * 74
        d.icon(glyph, 764, y, 28, "ink")
        d.text(808, y + 12, name, 17, 600)
        d.text(808, y + 34, what, 15, 400, "soft")
    d.box(764, 424, 472, 74, r=6, fill="panel", rim="edge", width=1.2)
    d.text(780, 452, "Memory and place in Kafka, saved together every 10 s", 15.5, 600)
    d.text(780, 476, "After a crash both go back to the same moment", 15, 400, "soft")
    d.wire((654, 196), (734, 196), ink="event", number=4)
    d.wire((740, 416), (660, 416), ink="watch", number=5)
    d.wire((486, 436), (data.R[0], 436), ink="watch", number=6)
    d.legend(300, 556, ("sync", None, "every payment"), ("event", None, "checks"), ("watch", None, "found"), ("good", None, "back to the next check"))
    return d
