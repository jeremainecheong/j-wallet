"""A shop changes databases while it sells."""

from tech import Diagram

ALT = (
    "Moving a shop between two separate CockroachDB clusters while customers pay it. The mover copies a snapshot of the shop, follows every change through a changefeed, and compares all "
    "rows. The cutover has four steps: close the source, drain the last changes, check the balances, open the target. It takes 0.33 to 0.44 seconds, and payments that arrive meanwhile wait "
    "in core. If the mover crashes, a waiting payment rolls the cutover back after 1.5 seconds. Afterwards changes are replicated the other way, so the shop can move back."
)
STEPS = (
    ("1  Close", "the source finishes", "work in progress"),
    ("2  Drain", "the target gets", "the last changes"),
    ("3  Check", "every balance is", "equal on both"),
    ("4  Open", "the target goes live,", "waiting payments resume"),
)


def draw(theme):
    d = Diagram(1290, 730, theme, ALT)
    people = d.node(90, 150, None, "Customers", "keep paying", glyph="Users")
    core = d.node(330, 150, "ruby", "core", ["reads one row:", "is the shop", "on this cluster?"])
    d.wire(people.R, core.L, ink="sync", label="pay")
    d.group(560, 40, 690, 200, "Source: CockroachDB cluster", "data", "cockroach")
    d.group(560, 300, 690, 200, "Target: second cluster", "data", "cockroach")
    for y, state in ((150, "lives_here: yes, then no"), (410, "lives_here: no, then yes")):
        d.node(640, y, None, "Shop ledger", state, glyph="Store", side=True)
        d.node(960, y, None, "other_cluster", ["one account for everyone else,", "so every journal sums to 0"], glyph="Scale", side=True)
    d.wire(core.R, (609, 150), ink="sync", label="before")
    d.wire((361, 168), (460, 168), (460, 410), (609, 410), ink="sync", dash="7 5", label="after")
    d.node(330, 410, "ruby", "mover", ["can crash at", "any point"])
    d.wire((700, 240), (700, 300), ink="event", both=True, label="snapshot, then changefeed", at=(830, 270))
    d.wire((330, 379), (330, 270), (560, 270), (690, 270), ink="line", dash="4 4")

    d.group(40, 540, 1210, 150, "Cutover: 0.33 to 0.44 s, measured", "app", glyph="Repeat")
    for i, (title, *rows) in enumerate(STEPS):
        x = 76 + i * 230
        d.text(x, 598, title, 17.5, 600)
        for j, row in enumerate(rows):
            d.text(x, 622 + j * 20, row, 15, 400, "soft")
    d.panel(985, 572, 250, 100, "If the mover crashes", ["a waiting payment rolls back", "the move after 1.5 s"])
    d.key(("sync", None, "payments before the cutover"), ("sync", "7 5", "payments after it"), ("event", None, "copied changes"), ("line", "4 4", "control"))
    return d
