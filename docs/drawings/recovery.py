"""What puts things right again, from a lost packet to a lost disk."""

from tech import Diagram

ALT = (
    "Recovery at five levels. A lost answer is asked for again with the same key. A lost copy of a service is replaced while the others carry on. A lost workflow is "
    "started again by a sweep every five minutes. A missed Stripe event is found by comparing with Stripe's list every 15 minutes. A lost disk is restored "
    "from backups made every 15 minutes. Afterwards the books are added up again."
)
ROWS = [
    ("A lost answer", "grpc", None, "Ask again", ["same key, so one effect;", "0.25 to 2 s apart, 5 times"], "milliseconds", "nobody notices"),
    ("A dead copy", "kubernetes", None, "Another copy answers", ["gRPC takes turns, retries go", "to a different copy"], "not noticed", "no request failed"),
    ("A database server", "cockroach", None, "The other two carry on", ["core runs the call again", "after 0, 0.1 and 0.4 s"], "3 to 5 seconds", "0 payments lost"),
    ("A stuck workflow", "temporal", None, "Sweep every 5 minutes", ["starts lost workflows again;", "each can begin from the top"], "up to 5 minutes", "0 payments lost"),
    ("A missed webhook", "stripe", None, "Compare every 15 minutes", ["Stripe's list of events", "against the ones we stored"], "up to 15 minutes", "each applied once"),
    ("A lost disk", "aws-s3", None, "Restore the backup", ["full every day, changes", "every 15 minutes, 14 days"], "restored in 11 s*", "at most 15 minutes of data"),
]


def draw(theme):
    d = Diagram(1290, 700, theme, ALT)
    for x, words in ((44, "What is lost"), (300, "What puts it right"), (836, "Noticed for"), (1064, "What it costs")):
        d.text(x, 52, words, 15.5, 600, "soft")
    for i, (lost, logo, glyph, name, rows, how_long, cost) in enumerate(ROWS):
        y = 110 + i * 88
        d.rule(30, y - 44, 1260, y - 44, "edge")
        d.text(44, y + 6, lost, 18, 600)
        d.wire((230, y), (282, y), ink="line")
        d.tile(logo, 326, y, 56)
        d.text(374, y + 6, name, 17, 600)
        for j, row in enumerate(rows):
            d.text(600, y - 5 + j * 21, row, 15.5, 400, "soft")
        d.text(836, y + 6, how_long, 17, 600, "good" if i < 2 else "ink")
        d.text(1064, y + 6, cost, 16.5, 400, "ink")
    d.rule(30, 594, 1260, 594, "edge")
    d.box(30, 612, 1230, 58, r=8, fill="panel", rim="edge", width=1.2)
    d.icon("Scale", 48, 628, 26)
    d.text(88, 636, "Then the books are added up again: every journal is zero, every balance is the sum of its lines, and every confirmed payment is still there", 15.5, 500)
    d.text(88, 657, "28,759 payments confirmed during these drills, 0 missing.   * for 36,000 journals; it grows with the data", 14.5, 400, "soft")
    return d
