"""Our own ledger engine and the simulator around it. Figures: docs/scorecard.md, "Our own ledger engine"."""

from tech import Diagram

RATE, THREADS = "38,990", 300
ALT = (
    "The ledger engine. Requests arrive at network threads, which take them apart. The log thread writes everybody who is waiting as one record to a "
    "log on disk, and a copier on another machine writes it to its own disk. Only when both have it does the one thread that owns the balances change them and answer. Whoever arrives meanwhile goes into "
    "the next record. The copy gives damaged records back, and can take over if the first machine is lost. Snapshots are made by a process that reads the finished files. "
    f"With {THREADS} people paying at once it confirms {RATE} payments a second. Below: the same code runs in a made-up world where disk, network, clock and customers follow "
    "from one seed, and a judge compares every answer with a second set of books."
)


def draw(theme):
    d = Diagram(1290, 800, theme, ALT)
    d.group(30, 34, 930, 372, "jwallet_engine: one thread owns every balance, so nobody waits for a lock", "app", "python")
    people = d.node(96, 190, None, f"{THREADS} people", ["each with one", "payment"], glyph="Users")
    net = d.node(276, 190, None, "Network threads", ["take requests", "apart"], glyph="Layers", size=54)
    d.wire(people.R, net.L, ink="sync")
    d.text(470, 92, "Waiting", 15.5, 600, "ink", "middle")
    for i in range(12):
        x, y = 418 + (i % 3) * 36, 106 + (i // 3) * 36
        d.box(x, y, 30, 30, r=5, fill="sync", rim=None)
        d.icon("CreditCard", x + 6, y + 6, 18, "paper")
    d.wire(net.R, (412, 190), ink="sync")
    log = d.node(660, 130, None, "The log, on disk", ["one record for", "all who wait"], glyph="Receipt", size=60)
    d.wire((528, 130), log.L, ink="data", label="1", at=(576, 130))
    books = d.node(860, 130, None, "The books", ["one thread,", "all in memory"], glyph="Scale", size=60)
    d.wire(log.R, books.L, ink="good", label="4 both have it", at=(762, 130))
    d.wire((860, 228), (860, 330), (96, 330), (96, 290), ink="good", label="5 only now everybody hears yes or no", at=(480, 330))
    d.text(48, 374, "While one record is on its way, whoever arrives goes into the next. Nobody waits for a group to fill.", 15, 400, "soft")

    d.group(984, 34, 276, 372, "Another machine", "watch", glyph="Layers")
    copy = d.node(1122, 130, None, "A copy of the log", ["the same, byte for byte,", "on a disk of its own"], glyph="Receipt", size=60)
    d.wire((648, 90), (648, 64), (1134, 64), (1134, 92), ink="watch", label="2", at=(760, 64))
    d.wire((1110, 96), (1110, 80), (672, 80), (672, 96), ink="good", label="3 I have it", at=(880, 80))
    d.text(1010, 284, "If a block goes bad on either,", 15, 400, "soft")
    d.text(1010, 304, "the other gives it back. If the", 15, 400, "soft")
    d.text(1010, 324, "engine's machine is gone, the", 15, 400, "soft")
    d.text(1010, 344, "copy goes on with everything", 15, 400, "soft")

    d.group(30, 430, 1230, 200, "The simulator: the same code in a made-up world. One number decides everything, so any failure can be watched again", "bad", glyph="Activity")
    seed = d.node(110, 516, None, "seed 7", ["always the", "same story"], glyph="Search", size=54)
    troubles = [
        ("Lock", "The power goes", "in the middle of a write"),
        ("X", "Blocks go bad", "long after they were written"),
        ("RefreshCw", "Messages", "lost, doubled, late, damaged"),
        ("Clock", "The clock jumps", "by minutes, both ways"),
    ]
    for i, (glyph, name, what) in enumerate(troubles):
        x, y = 210 + (i % 2) * 306, 482 + (i // 2) * 66
        d.box(x, y, 292, 54, r=6, fill="panel", rim="bad", width=1.3)
        d.icon(glyph, x + 12, y + 14, 26, "bad")
        d.text(x + 50, y + 23, name, 15.5, 600)
        d.text(x + 50, y + 43, what, 14.5, 400, "soft")
    d.wire(seed.R, (204, 516), ink="bad")
    judge = d.node(900, 516, "python", "The judge", ["keeps books of its own"], size=58)
    d.wire((814, 516), judge.L, ink="watch")
    d.text(1000, 500, "Was every answer true, in", 15, 400, "soft")
    d.text(1000, 520, "the order things happened?", 15, 400, "soft")
    d.text(1000, 540, "Is every cent still there?", 15, 400, "soft")
    d.text(1000, 560, "Did everybody get an answer?", 15, 400, "soft")

    d.panel(30, 654, 400, 118, "Beside the real ledger", ["It follows every commit in CockroachDB, and", "about once a second every balance that", "changed has to be the same in both"], 15.5)
    d.panel(454, 654, 392, 118, "Would the simulator notice?", ["21 mistakes were put in on purpose, such as", "answering before the disk has it. It found", "every one"], 15.5)
    d.panel(868, 654, 392, 118, "What it is not", ["If one of the two machines is gone, it stops", "until a person decides. It runs beside the", "ledger, and nothing depends on it"], 15.5)
    return d
