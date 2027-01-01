"""A new core answers what the running one is asked, on a copy, before anybody meets it."""

from tech import Diagram

ALT = (
    "Trying a new version first. Customers ask the running core, which also notes requests and answers on a tape in memory. The database is copied twice, as of one moment. "
    "The running version and the new one are then asked the same things, each on its own copy, in a network without a way out. Every answer is compared, then every table. "
    "The verdict is ready, not ready, or none, and only ready lets a release go on. All 22 mistakes that were hidden in new versions were found."
)


def draw(theme):
    d = Diagram(1290, 730, theme, ALT)
    people = d.node(84, 130, None, "Customers", "notice nothing", glyph="Users")
    live = d.node(300, 130, "ruby", "running core", rim="app")
    base = d.node(300, 360, "cockroach", "the database", rim="data")
    d.wire(people.R, live.L, ink="sync")
    d.wire(live.B, base.T, ink="sync")
    d.group(430, 34, 560, 470, "A trial, in a network without a way out", "bad", "docker", dash="7 5")
    tape = d.node(520, 130, None, "the tape", ["requests and", "answers"], glyph="Receipt")
    old = d.node(700, 130, "ruby", "running version", size=58)
    new = d.node(700, 350, "ruby", "new version", ["with its migrations"], size=58, rim="good")
    a = d.node(900, 130, "cockroach", "copy A", size=58)
    b = d.node(900, 350, "cockroach", "copy B", size=58)
    d.wire(live.R, tape.L, ink="watch", dash="6 4", label="notes", at=(412, 130))
    d.wire(tape.R, old.L, ink="sync")
    d.wire((tape.R[0], 144), (610, 144), (610, 350), new.L, ink="sync")
    d.wire(old.R, a.L, ink="sync")
    d.wire(new.R, b.L, ink="sync")
    d.wire(base.R, (400, 360), (400, 470), (900, 470), (900, b.B[1]), ink="event", label="two copies, as of one moment", at=(600, 470))
    judge = d.node(1130, 130, None, "Compare", ["every answer,", "then every table"], glyph="Scale")
    d.wire((a.R[0], 130), judge.L, ink="watch")
    d.wire((b.R[0], 350), (1040, 350), (1040, 144), (judge.L[0], 144), ink="watch")
    for i, (ink, title, words) in enumerate((("good", "Ready", "the release goes on"), ("bad", "Not ready", "one cent is enough"), ("faint", "No verdict", "stops it too"))):
        y = 280 + i * 62
        d.box(1078, y, 6, 42, r=3, fill=ink, rim=None)
        d.text(1096, y + 17, title, 16.5, 600)
        d.text(1096, y + 38, words, 15, 400, "soft")
    d.panel(30, 540, 392, 160, "Ids stand for things", ["Order 3f2 here may be a91 there, and then", "has to be a91 everywhere. Amounts, states", "and error codes must be equal"], 15.5)
    d.panel(449, 540, 392, 160, "Would it notice?", ["22 new versions with one mistake each:", "all 22 found. At first it was 18, because", "nobody did what the others break"], 15.5)
    d.panel(868, 540, 392, 160, "What it costs", ["7.5 µs for a request while a trial reads.", "Customers never wait for it, and nothing", "is sent to Kafka or to Stripe"], 15.5)
    return d
