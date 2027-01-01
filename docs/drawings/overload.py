"""What happens when more people come than the machine can serve."""

from tech import Diagram

ALT = (
    "Load shedding. As requests queue at edge_api it rejects the lowest priority first: browsing from 35 percent full, opening a checkout from 70 percent, and payments only when the queue is "
    "full. Rejected requests get a 503 with a Retry-After header. Behind it, core's 256 threads, a fifth of them reserved for payments, wait at most 4 seconds for 16 database connections, "
    "and fraud checks have 8 connections of their own. At 200 requests a second, twice as many payments are answered as before."
)
# Offered a second, all answered on the first try, payments answered. From docs/scorecard.md
RAMP = [(120, 100, 100), (150, 99.2, 100), (200, 65.7, 100), (300, 39.4, 80.2)]
BEFORE = {200: 52, 300: 30}


def draw(theme):
    d = Diagram(1290, 800, theme, ALT)
    visitors = d.node(80, 200, None, "Traffic", ["spike"], glyph="Users")
    d.group(170, 34, 470, 350, "edge_api: priority queue", "app", "rails")
    x, y, w, h = 200, 96, 410, 62
    d.box(x, y, w, h, r=6, fill="panel", rim="app", width=1.5)
    for i in range(20):
        d.box(x + 9 + i * 19.9, y + 12, 14, h - 24, r=3, fill="sync" if i < 15 else "bar", rim=None)
    d.text(x, 182, "Requests waiting", 15.5, 600)
    d.text(x + w, 182, "150 at most", 15, 400, "soft", "end")
    for i, (share, name, what, ink) in enumerate(
        [("35%", "Browsing", "pages, lists, reports shed first", "good"), ("70%", "Checkout", "opening a checkout, till sales", "watch"), ("100%", "Paying", "shed last", "bad")]
    ):
        yy = 222 + i * 44
        d.box(x, yy - 20, 58, 30, r=15, fill="none", rim=ink, width=1.8)
        d.text(x + 29, yy + 1, share, 15, 600, "ink", "middle")
        d.text(x + 74, yy + 1, name, 16.5, 600)
        d.text(x + 158, yy + 1, what, 15, 400, "soft")
    d.text(x, 358, "503 with Retry-After: 1 to 4 s. The website retries automatically", 14.5, 400, "soft")

    d.group(700, 34, 560, 350, "core: bounded queues", "app", "ruby")
    core = d.node(768, 150, "ruby", "256 threads", ["wait up to 4 s;", "1 in 5 reserved", "for paying"], rim="app")
    pool = d.node(946, 150, None, glyph="Layers", title="16 connections", sub=["for payments", "and pages"])
    risk = d.node(946, 296, None, "8 connections", "for fraud checks", glyph="ShieldCheck")
    db = d.node(1160, 150, "cockroach", "CockroachDB", ["40001: retries the", "transaction", "5 times, with jitter"], rim="data")
    d.wire(visitors.R, (164, 200), ink="sync")
    d.wire((646, 150), core.L, ink="sync")
    d.wire(core.R, pool.L, ink="sync")
    d.wire(pool.R, db.L, ink="sync")
    d.wire((core.R[0], 168), (858, 168), (858, 296), risk.L, ink="watch")
    d.wire(risk.R, (1060, 296), ink="watch")
    d.text(1068, 291, "150 ms limit, then a", 14.5, 400, "soft")
    d.text(1068, 311, "breaker opens for 5 s", 14.5, 400, "soft")

    # The proof
    d.text(40, 436, "Payments answered within a second on the first try, as load exceeds the capacity of one 4-core machine", 17, 600)
    left, top, bottom, right = 100, 478, 700, 860
    for v in (0, 50, 100):
        yy = bottom - (bottom - top) * v / 100
        d.rule(left, yy, right, yy, "edge")
        d.text(left - 12, yy + 5, f"{v}%", 15, 400, "soft", "end", tabular=True)
    group = (right - left) / 4
    for i, (rate, every, pay) in enumerate(RAMP):
        bars = [("sync", pay), ("faint", BEFORE.get(rate)), ("bar", every)]
        bars = [b for b in bars if b[1] is not None]
        bw = 44
        start = left + i * group + (group - len(bars) * (bw + 3)) / 2
        for j, (ink, v) in enumerate(bars):
            hh = (bottom - top) * v / 100
            xx = start + j * (bw + 3)
            d.add(f'<path d="M{xx:.1f} {bottom}V{bottom - hh + 4:.1f}a4 4 0 0 1 4 -4h{bw - 8}a4 4 0 0 1 4 4V{bottom}z" fill="{d.ink(ink)}"/>')
            d.text(xx + bw / 2, bottom - hh - 7, f"{v:g}", 14.5, 600, "ink", "middle", tabular=True)
        d.text(left + (i + 0.5) * group, bottom + 24, f"{rate} a second", 15.5, 500, "ink", "middle")
    d.rule(left, bottom, right, bottom, "faint", 1.5)
    for yy, ink, a, b in (
        (500, "sync", "Payments, now", "100% at 200 a second"),
        (556, "faint", "Payments, before", "without priorities"),
        (612, "bar", "Everything, now", "pages are shed before payments"),
    ):
        d.box(900, yy - 13, 18, 18, r=4, fill=ink, rim=None)
        d.text(930, yy + 2, a, 16.5, 600)
        d.text(930, yy + 23, b, 15, 400, "soft")
    d.text(900, 678, "Highest load at 99% success: 150", 15, 500, "ink")
    d.text(900, 698, "requests a second, including payments", 15, 500, "ink")
    d.text(40, 768, "make ramp: 8 seconds per step. The load generator, all services and the database share the same 4 cores", 14.5, 400, "faint")
    d.key(("sync", None, "request"), ("watch", None, "fraud check"))
    return d
