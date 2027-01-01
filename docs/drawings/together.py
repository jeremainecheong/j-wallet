"""Payments that arrive together share a transaction. Figures: docs/scorecard.md, "The most payments a second"."""

from tech import Diagram

BEFORE, NOW = 108, 754  # payments a second, the most one machine takes
TRIPS_BEFORE, TRIPS_NOW = 18, 7  # to the database: for one payment, for a whole group
ALT = (
    "Group commit. Before, each payment made 18 round trips to the database and its own commit: 108 a second at most. Now a free lane takes all waiting payments and commits them in one "
    "SERIALIZABLE transaction with 7 round trips: 754 a second. A single payment does not wait for a batch. If a wallet is in use by the other lane, its payment waits for the next batch. "
    "Each payment keeps its own journal, event and idempotency key."
)


def draw(theme):
    d = Diagram(1290, 760, theme, ALT)
    d.group(30, 34, 330, 400, "Before: individual commits", "bad", glyph="Clock")
    old = d.node(296, 210, "cockroach", "", size=56, rim="data")
    for y in (110, 210, 310):
        pay = d.node(84, y, None, "", glyph="CreditCard", size=48)
        if y == 210:
            d.wire(pay.R, old.L, ink="bad", label=f"{TRIPS_BEFORE} trips", at=(190, 210))
    d.wire((118, 110), (296, 110), old.T, ink="bad", label=f"{TRIPS_BEFORE} trips", at=(190, 110))
    d.wire((118, 310), (296, 310), (296, 252), ink="bad", label=f"{TRIPS_BEFORE} trips", at=(190, 310))
    d.text(48, 382, "One commit for each payment,", 15, 400, "soft")
    d.text(48, 403, "with many database round trips", 15, 400, "soft")

    d.group(384, 34, 876, 400, "After: group commit", "good", "ruby")
    d.text(470, 92, "Waiting", 15.5, 600, "ink", "middle")
    for i in range(12):
        x, y = 420 + (i % 3) * 36, 108 + (i // 3) * 36
        d.box(x, y, 30, 30, r=5, fill="watch" if i == 7 else "sync", rim=None)
        d.icon("CreditCard", x + 6, y + 6, 18, "paper")
    d.text(470, 280, "one key each", 14.5, 400, "soft", "middle")
    for y, title, rows, n_ in ((92, "Lane 1", ["the first request commits", "for the whole group"], 7), (232, "Lane 2", ["runs in parallel, on", "another balance shard"], 4)):
        d.box(620, y, 300, 112, r=6, fill="panel", rim="good", width=1.5)
        d.text(636, y + 26, title, 16.5, 600)
        d.text(700, y + 26, rows[0], 14.5, 400, "soft")
        d.text(700, y + 46, rows[1], 14.5, 400, "soft")
        for i in range(n_):
            d.box(636 + i * 36, y + 64, 30, 30, r=5, fill="sync", rim=None)
            d.icon("CreditCard", 642 + i * 36, y + 70, 18, "paper")
    d.wire((536, 180), (580, 180), (580, 148), (614, 148), ink="sync")
    d.wire((536, 180), (580, 180), (580, 288), (614, 288), ink="sync")
    d.box(420, 320, 30, 30, r=5, fill="watch", rim=None)
    d.icon("CreditCard", 426, 326, 18, "paper")
    d.text(462, 333, "Wallet busy in lane 1:", 14.5, 400, "soft")
    d.text(462, 353, "joins the next group", 14.5, 400, "soft")
    db = d.node(1150, 218, "cockroach", "CockroachDB", ["one transaction", "per group"], size=72, rim="data")
    d.wire((926, 148), (1030, 148), (1030, 204), (db.L[0], 204), ink="good", label=f"{TRIPS_NOW} trips", at=(976, 148))
    d.wire((926, 288), (1030, 288), (1030, 232), (db.L[0], 232), ink="good", label=f"{TRIPS_NOW} trips", at=(976, 288))
    d.text(402, 396, "A payment that arrives alone is committed right away. Groups grow while they commit within 0.6 s and shrink", 15, 400, "soft")
    d.text(402, 416, "when they do not, similar to TCP congestion control", 15, 400, "soft")

    d.text(40, 484, "Peak throughput on one 4-core machine", 17, 600)
    for y, name, value, ink in ((506, "Before", BEFORE, "faint"), (548, "After", NOW, "good")):
        d.text(110, y + 20, name, 16, 500, "ink", "end")
        w = value / NOW * 900
        d.box(126, y, w, 28, r=4, fill=ink, rim=None)
        d.text(126 + w + 12, y + 20, f"{value} a second", 16, 600, tabular=True)
    d.panel(30, 606, 400, 124, "Each payment keeps", ["Its own journal, event and idempotency key.", "It is confirmed only after the commit"], 15.5)
    d.panel(454, 606, 392, 124, "If one is refused", ["The others still go through. If the whole", "group fails, it is split in half and retried"], 15.5)
    d.panel(868, 606, 392, 124, "If the response is lost", ["Clients retry, and their idempotency keys", "return the actual result"], 15.5)
    d.key(("bad", None, "one commit per payment"), ("sync", None, "waiting payments"), ("good", None, "one commit per group"))
    return d
