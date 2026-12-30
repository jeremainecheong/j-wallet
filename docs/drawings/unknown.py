"""Stripe does not answer: what happens to the payment."""

from tech import Diagram as Drawing

ALT = (
    "A payment whose answer from Stripe never came. For ten minutes the same request is repeated with the same key. Then the attempt is "
    "UNKNOWN and the order cannot be paid a second time. Until 23 hours it asks again with the same key; after that it searches Stripe for our reference. "
    "If Stripe still has no record after 25 hours the attempt ends as FAILED and nobody is charged. A webhook can settle it at any moment."
)


def draw(theme):
    d = Drawing(1200, 470, theme, ALT)
    d.text(40, 76, "Stripe does not answer", 25, 700)
    d.text(40, 105, "Did the money move? Nobody guesses, and nobody is charged twice", 16.5, 400, "soft")

    stops = [40, 262, 560, 858, 1160]
    y = 190
    d.box(stops[0], y - 9, stops[1] - stops[0], 18, r=9, fill="wash", rim=None)
    d.box(stops[1] + 4, y - 9, stops[3] - stops[1] - 4, 18, r=9, fill="watch", rim=None)
    d.text((stops[1] + stops[3]) / 2, y + 5, "UNKNOWN: this order cannot be paid again meanwhile", 14, 600, "paper", "middle")
    for x, when in zip(stops, ["Now", "10 minutes", "23 hours", "25 hours"]):
        d.text(x + 2, y - 24, when, 15.5, 600)
    d.box(stops[3] + 4, y - 9, stops[4] - stops[3] - 4, 18, r=9, fill="wash", rim=None)

    cards = [
        ("Repeat", "Try again", ["The same request with", "the same key, waiting", "longer each time"], 206),
        ("RefreshCw", "Ask again", ["Within 23 hours the key still", "works: Stripe gives its first", "answer, never a second charge"], 282),
        ("Search", "Look for it", ["The key has expired, so only", "search Stripe for the attempt", "id written on the payment"], 282),
        ("X", "Give up safely", ["Stripe never got it. FAILED,", "and not charged a day after", "the customer left"], 298),
    ]
    for x, (icon, title, rows, w) in zip(stops, cards):
        d.box(x + (4 if x > 40 else 0), y + 28, w, 132)
        d.icon(icon, x + 20, y + 44, 24)
        d.text(x + 54, y + 62, title, 18, 600)
        d.lines(x + 22, y + 92, rows, 15.5, ink="soft")

    d.box(40, 376, 1120, 58, r=29, fill="wash", rim=None)
    d.icon("Webhook", 62, 392, 26)
    d.text(100, 411, "At any moment", 16.5, 600)
    d.text(100 + d.measure("At any moment", 16.5, 600) + 12, 411, "Stripe's webhook, or the next answer, settles it: CAPTURED and in the books, or DECLINED and open to pay again", 16, 400, "soft")
    return d
