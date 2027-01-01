"""recon: the money checked on every processor at once, in Python without its global lock."""

from tech import Diagram

ALT = (
    "Reconciliation in free-threaded Python. Core schedules a run as a row. recon claims it, reads the ledger as a read-only user and Stripe's records at five requests a second, and compares "
    "them in several threads. Comparing 400,000 items takes 1.73 seconds with one thread and 0.71 with eight, 2.4 times faster. With the GIL, more threads do not help: 2.12 seconds with one, "
    "2.07 with eight."
)
THREADS = (1, 2, 4, 8)
FREE, LOCKED = (1.73, 1.16, 0.77, 0.71), (2.12, 2.46, 2.41, 2.07)


def draw(theme):
    d = Diagram(1290, 640, theme, ALT)
    core = d.node(90, 110, "ruby", "core", "schedules a run", rim="app")
    runs = d.node(300, 110, "cockroach", "recon.runs", ["a row is the job,", "SKIP LOCKED"], rim="data")
    d.group(430, 34, 520, 270, "recon: free-threaded Python 3.14t (no GIL)", "app", "python")
    for i in range(4):
        d.tile("python", 560 + i * 86, 128, 48)
        d.text(560 + i * 86, 176, f"thread {i + 1}", 14.5, 500, "soft", "middle")
    d.text(690, 224, "Each thread compares its own partition.", 15.5, 400, "soft", "middle")
    d.text(690, 247, "Without the GIL, 4 threads use 4 cores", 15.5, 400, "soft", "middle")
    d.text(690, 270, "gil_enabled is recorded with every run", 15.5, 400, "soft", "middle")
    books = d.node(1060, 110, "cockroach", "Ledger", "read only", rim="data")
    stripe = d.node(1060, 236, "stripe", "Stripe records", side=True)
    d.text(1104, 262, "5 requests a second", 15, 400, "soft")
    d.wire(core.R, runs.L, ink="sync", number=1)
    d.wire(runs.R, (424, 110), ink="sync", number=2)
    d.wire(books.L, (956, 110), ink="watch", dash="6 4", number=3)
    d.wire(stripe.L, (956, 236), ink="outside")
    # Chart
    d.text(40, 356, "Seconds to compare 400,000 items on 4 cores", 17, 600)
    left, right, top, bottom = 90, 800, 390, 570
    for v in (0, 1, 2):
        y = bottom - v / 2.6 * (bottom - top)
        d.rule(left, y, right, y, "edge")
        d.text(left - 14, y + 5, str(v), 15, 400, "soft", "end")
    xs = [left + 70 + i * 185 for i in range(4)]
    for x, n_ in zip(xs, THREADS):
        d.text(x, bottom + 25, f"{n_} thread{'s' if n_ > 1 else ''}", 15.5, 500, "ink", "middle")
    for values, ink, name, up in ((LOCKED, "faint", "With the GIL", -14), (FREE, "sync", "Without the GIL", 24)):
        ys = [bottom - v / 2.6 * (bottom - top) for v in values]
        d.add(f'<polyline points="{" ".join(f"{x},{y:.1f}" for x, y in zip(xs, ys))}" fill="none" stroke="{d.ink(ink)}" stroke-width="2.5" stroke-linejoin="round"/>')
        for x, y, v in zip(xs, ys, values):
            d.add(f'<circle cx="{x}" cy="{y:.1f}" r="6" fill="{d.ink(ink)}" stroke="{d.ink("paper")}" stroke-width="2"/>')
            d.text(x, y + up, f"{v:.2f}", 15, 600, "ink", "middle", tabular=True)
        d.text(right + 16, ys[-1] + 6, name, 16, 600)
    d.panel(
        960,
        372,
        300,
        216,
        "Why Python",
        ["This service only reads and", "computes. Its database user", "cannot change the ledger.", "Core decides how to handle", "each difference."],
        15.5,
    )
    d.key(("sync", None, "work"), ("watch", "6 4", "read only"), ("outside", None, "Stripe API"), ("step", None, "order of the steps"))
    return d
