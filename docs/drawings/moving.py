"""A shop changes databases while it sells."""

from tech import Diagram

ALT = (
    "Moving a shop between two separate CockroachDB clusters while customers pay it. The mover copies the shop as it was at one moment, follows every change "
    "through a changefeed, and compares all rows. Then it switches in four steps: close the old side, let the copy hear the last changes, compare the "
    "balances, open the new side. That takes 0.33 to 0.49 seconds, and payments that arrive meanwhile wait in core. If the mover dies, a waiting "
    "payment undoes the switch after 1.5 seconds. Afterwards the changes flow the other way, so the shop can go back."
)
STEPS = (
    ("1  Close", "the old side finishes", "what is under way"),
    ("2  Drain", "the copy hears", "the last changes"),
    ("3  Check", "every balance is", "the same on both"),
    ("4  Open", "the new side starts,", "waiting payments go on"),
)


def draw(theme):
    d = Diagram(1290, 730, theme, ALT)
    people = d.node(90, 150, None, "Customers", "pay all the time", glyph="Users")
    core = d.node(330, 150, "ruby", "core", ["asks one row:", "does the shop", "live here?"])
    d.wire(people.R, core.L, ink="sync", label="pay")
    d.group(560, 40, 690, 200, "Home: one CockroachDB cluster", "data", "cockroach")
    d.group(560, 300, 690, 200, "Second: another cluster", "data", "cockroach")
    for y, state in ((150, "lives_here: yes, then no"), (410, "lives_here: no, then yes")):
        d.node(640, y, None, "The shop's books", state, glyph="Store", side=True)
        d.node(960, y, None, "other_cluster", ["everybody else in one account,", "so every journal adds up to 0"], glyph="Scale", side=True)
    d.wire(core.R, (609, 150), ink="sync", label="before")
    d.wire((361, 168), (460, 168), (460, 410), (609, 410), ink="sync", dash="7 5", label="after")
    mover = d.node(330, 410, "ruby", "mover", ["may die at", "any moment"])
    d.wire((700, 240), (700, 300), ink="event", both=True, label="snapshot, then changefeed", at=(830, 270))
    d.wire((330, 379), (330, 270), (560, 270), (690, 270), ink="line", dash="4 4")

    d.group(40, 540, 1210, 150, "The switch: 0.33 to 0.49 s, measured", "app", glyph="Repeat")
    for i, (title, *rows) in enumerate(STEPS):
        x = 76 + i * 230
        d.text(x, 598, title, 17.5, 600)
        for j, row in enumerate(rows):
            d.text(x, 622 + j * 20, row, 15, 400, "soft")
    d.panel(985, 572, 250, 100, "If the mover dies", ["a waiting payment undoes it", "after 1.5 s, by itself"])
    return d
