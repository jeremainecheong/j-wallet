"""Three ways to find out whether the money is ever wrong. Figures: docs/correctness.md."""

from tech import Diagram

ALT = (
    "How the money rules are checked. Proven: five kinds of TLA+ model go through every order of events in a small world, the largest 2,419,427 states, and 21 mistakes made on purpose are "
    "all found. Tested: 24 clients move money between a few wallets while database servers, copies of core, the network and clocks are broken at random; "
    "a judge replays everything in the database's own order. 65 breakages, 5,525 confirmed, none wrong. Watched: every cent on its way belongs to an "
    "open payout, refund, hold or dispute, or an alert is raised."
)


def draw(theme):
    d = Diagram(1290, 812, theme, ALT)
    # Proven
    d.group(30, 34, 400, 560, "Proven: the design, in every state", "data", glyph="Layers")
    for i, (name, what) in enumerate(
        [
            ("Requests", "late, twice, or never"),
            ("CardPayments", "Stripe answers late, or not"),
            ("Payouts", "banks that send it back"),
            ("Batches", "several leaders at once"),
            ("Moves", "a mover that oversleeps"),
        ]
    ):
        y = 84 + i * 46
        d.box(50, y, 360, 38, r=5, fill="panel", rim="data", width=1.3)
        d.text(64, y + 25, f"{name}.tla", 15.5, 600)
        d.text(396, y + 25, what, 14.5, 400, "soft", "end")
    d.wire((230, 316), (230, 352), ink="data")
    # A small state graph
    dots = {(230, 366): "start", (130, 404): "", (230, 404): "", (330, 404): "", (90, 446): "", (170, 446): "", (250, 446): "", (330, 446): ""}
    links = [
        ((230, 366), (130, 404)),
        ((230, 366), (230, 404)),
        ((230, 366), (330, 404)),
        ((130, 404), (90, 446)),
        ((130, 404), (170, 446)),
        ((230, 404), (170, 446)),
        ((230, 404), (250, 446)),
        ((330, 404), (250, 446)),
        ((330, 404), (330, 446)),
    ]
    for (ax, ay), (bx, by) in links:
        d.rule(ax, ay, bx, by, "faint", 1.4)
    for x, y in dots:
        d.box(x - 9, y - 9, 18, 18, r=9, fill="data", rim=None)
    d.text(230, 488, "TLC tries every order: 2,419,427 states", 15.5, 600, "ink", "middle")
    d.text(230, 510, "in the largest. No rule is ever broken", 15.5, 400, "soft", "middle")
    d.text(230, 552, "make prove", 15, 600, "data", "middle")
    d.text(230, 573, "about a minute", 14.5, 400, "soft", "middle")
    # Tested
    d.group(454, 34, 806, 560, "Tested: the real system, while it is being broken", "bad", glyph="Activity")
    clients = d.node(528, 200, None, "24 clients", ["pay, refund, send;", "hang up, ask twice"], glyph="Users")
    c1 = d.node(730, 130, "ruby", "core 1", size=54, rim="app")
    c2 = d.node(730, 270, "ruby", "core 2", size=54, rim="app")
    dbs = [d.node(960, y, "cockroach", f"server {i + 1}", size=54, rim="data") for i, y in enumerate((104, 200, 296))]
    for c in (c1, c2):
        d.wire(clients.R, (630, 200), (630, c.y), c.L, ink="sync")
    d.wire(c1.R, (850, 130), (850, 104), dbs[0].L, ink="sync")
    d.wire(c2.R, (850, 270), (850, 296), dbs[2].L, ink="sync")
    d.wire((c2.R[0], 262), (870, 262), (870, 200), dbs[1].L, ink="sync")
    for i, (glyph, name, times) in enumerate([("X", "Killed", "13 times"), ("Clock", "Frozen", "17 times"), ("Lock", "Cut off", "21 times"), ("RefreshCw", "Wrong clock", "14 times")]):
        y = 92 + i * 62
        d.icon(glyph, 1086, y, 26, "bad")
        d.text(1124, y + 12, name, 16, 600)
        d.text(1124, y + 31, times, 14.5, 400, "soft")
    d.box(1070, 74, 172, 262, r=6, fill="none", rim="bad", width=1.4, dash="6 4")
    d.wire((1066, 200), (dbs[1].R[0] + 4, 200), ink="bad", dash="6 4")
    judge = d.node(730, 440, "python", "The judge", size=62)
    d.wire((528, 304), (528, 440), judge.L, ink="watch", label="what each was told", at=(604, 440))
    d.wire((960, 366), (960, 440), judge.R, ink="watch", label="what was committed", at=(868, 440))
    d.text(1000, 412, "Replays it all in the", 15, 400, "soft")
    d.text(1000, 432, "database's own order:", 15, 400, "soft")
    d.text(1000, 452, "was every answer true?", 15, 400, "soft")
    for i, (value, words) in enumerate((("5,525", "confirmed"), ("31,812", "refused for good"), ("18,883", "balances read"), ("0", "wrong"))):
        x = (490, 668, 890, 1096)[i]
        w = d.text(x, 554, value, 23, 700, "good" if value == "0" else "ink", tabular=True)
        d.text(x + w + 9, 553, words, 15, 400, "soft")
    # Watched, and would it notice
    d.panel(
        30,
        618,
        400,
        162,
        "Would these notice a mistake?",
        ["Mistakes were made on purpose: 21 in the", "models, 7 in the real core, 14 kinds of planted", "wrong for the judge itself. All were found.", "A check that never fails proves little."],
        15.5,
    )
    d.panel(
        454,
        618,
        392,
        162,
        "Watched, all the time",
        ["Every cent on its way has to belong to an", "open payout, refund, hold, dispute or top-up,", "shop by shop, at every moment. If one does", "not, an alert wakes somebody."],
        15.5,
    )
    d.panel(
        868,
        618,
        392,
        162,
        "What it found",
        [
            "A payout could be given back although Stripe",
            "had sent it, if an answer was lost and our key",
            "stopped working in the same minutes. Found by",
            "writing the model, before it ever happened.",
            "Fixed.",
        ],
        15.5,
    )
    return d
