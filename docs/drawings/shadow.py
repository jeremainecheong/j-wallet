"""A new core answers what the running one is asked, on a copy, before anybody meets it."""

from tech import Diagram

ALT = (
    "Shadow testing. Customers call the running core, which also records requests and responses in memory. The database is copied twice at the same timestamp. The running version and the new "
    "one then replay the same requests, each on its own copy, in an isolated network. Every response is compared, then every table. The result is ready, not ready, or no result, and only "
    "ready allows a release to continue. All 22 bugs injected into new versions were found."
)


def draw(theme):
    d = Diagram(1290, 730, theme, ALT)
    people = d.node(84, 130, None, "Customers", "not affected", glyph="Users")
    live = d.node(300, 130, "ruby", "running core", rim="app")
    base = d.node(300, 360, "cockroach", "database", rim="data")
    d.wire(people.R, live.L, ink="sync")
    d.wire(live.B, base.T, ink="sync")
    d.group(430, 34, 560, 470, "Test environment, isolated network", "bad", "docker", dash="7 5")
    tape = d.node(520, 130, None, "recording", ["requests and", "responses"], glyph="Receipt")
    old = d.node(700, 130, "ruby", "running version", size=58)
    new = d.node(700, 350, "ruby", "new version", ["with its migrations"], size=58, rim="good")
    a = d.node(900, 130, "cockroach", "copy A", size=58)
    b = d.node(900, 350, "cockroach", "copy B", size=58)
    d.wire(live.R, tape.L, ink="watch", dash="6 4", label="record", at=(412, 130))
    d.wire(tape.R, old.L, ink="sync")
    d.wire((tape.R[0], 144), (610, 144), (610, 350), new.L, ink="sync")
    d.wire(old.R, a.L, ink="sync")
    d.wire(new.R, b.L, ink="sync")
    d.wire(base.R, (400, 360), (400, 470), (900, 470), (900, b.B[1]), ink="event", label="two identical snapshots", at=(600, 470))
    judge = d.node(1130, 130, None, "Compare", ["every response,", "then every table"], glyph="Scale")
    d.wire((a.R[0], 130), judge.L, ink="watch")
    d.wire((b.R[0], 350), (1040, 350), (1040, 144), (judge.L[0], 144), ink="watch")
    for i, (ink, title, words) in enumerate((("good", "Ready", "release continues"), ("bad", "Not ready", "release is blocked"), ("faint", "No verdict", "release is blocked"))):
        y = 280 + i * 62
        d.box(1078, y, 6, 42, r=3, fill=ink, rim=None)
        d.text(1096, y + 17, title, 16.5, 600)
        d.text(1096, y + 38, words, 15, 400, "soft")
    d.panel(30, 540, 392, 160, "Comparison", ["Amounts, states and error codes must be", "equal. Generated IDs may differ, but must", "map one to one"], 15.5)
    d.panel(449, 540, 392, 160, "Detection rate", ["All 22 planted bugs were found. The first", "attempt found 18, because the recorded", "traffic did not cover the other four"], 15.5)
    d.panel(868, 540, 392, 160, "Overhead", ["7.5 µs per request while recording.", "Customers never wait for a test, and nothing", "is sent to Kafka or Stripe"], 15.5)
    d.key(("sync", None, "request"), ("watch", "6 4", "recording"), ("event", None, "database snapshot"), ("watch", None, "results to compare"))
    return d
