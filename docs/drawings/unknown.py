"""Stripe does not answer: what happens to the payment."""

from tech import Diagram as Drawing

ALT = (
    "Handling a Stripe timeout. For ten minutes the same request is retried with the same idempotency key. Then the attempt is UNKNOWN and the order cannot be paid a second time. Until 23 "
    "hours the key is replayed; after that Stripe is searched for our reference. If Stripe still has no record after 25 hours the attempt ends as FAILED and the customer is not charged. A "
    "webhook can resolve it at any time."
)


def draw(theme):
    d = Drawing(1200, 470, theme, ALT)
    d.text(40, 76, "Stripe timeout", 25, 700)
    d.text(40, 105, "Payment status unknown: no guessing, no double charge", 16.5, 400, "soft")

    stops = [40, 262, 560, 858, 1160]
    y = 190
    d.box(stops[0], y - 9, stops[1] - stops[0], 18, r=9, fill="wash", rim=None)
    d.box(stops[1] + 4, y - 9, stops[3] - stops[1] - 4, 18, r=9, fill="watch", rim=None)
    d.text((stops[1] + stops[3]) / 2, y + 5, "UNKNOWN: the order cannot be paid again yet", 14, 600, "paper", "middle")
    for x, when in zip(stops, ["Now", "10 minutes", "23 hours", "25 hours"]):
        d.text(x + 2, y - 24, when, 15.5, 600)
    d.box(stops[3] + 4, y - 9, stops[4] - stops[3] - 4, 18, r=9, fill="wash", rim=None)

    cards = [
        ("Repeat", "Retry", ["Same request, same", "idempotency key, with", "exponential backoff"], 206),
        ("RefreshCw", "Replay the key", ["Within 23 hours the key still", "works: Stripe returns its first", "response, never a second charge"], 282),
        ("Search", "Search Stripe", ["The key has expired, so", "search Stripe for the attempt", "id written on the payment"], 282),
        ("X", "Mark as failed", ["Stripe has no record. FAILED,", "and never charged a day after", "the customer left"], 298),
    ]
    for x, (icon, title, rows, w) in zip(stops, cards):
        d.box(x + (4 if x > 40 else 0), y + 28, w, 132)
        d.icon(icon, x + 20, y + 44, 24)
        d.text(x + 54, y + 62, title, 18, 600)
        d.lines(x + 22, y + 92, rows, 15.5, ink="soft")

    d.box(40, 376, 1120, 58, r=29, fill="wash", rim=None)
    d.icon("Webhook", 62, 392, 26)
    d.text(100, 411, "At any time", 16.5, 600)
    d.text(100 + d.measure("At any time", 16.5, 600) + 12, 411, "Stripe's webhook or the next response resolves it: CAPTURED and posted to the ledger, or DECLINED and payable again", 16, 400, "soft")
    return d
