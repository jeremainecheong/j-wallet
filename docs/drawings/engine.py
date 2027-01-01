"""Our own ledger engine and the simulator around it. Figures: docs/scorecard.md, "Our own ledger engine"."""

from tech import Diagram

RATE, THREADS = "38,990", 300
ALT = (
    "The ledger engine. Network threads parse incoming requests. The log thread writes all waiting requests as one record to a write-ahead log on disk, and a replica on a second machine "
    "writes the same record to its own disk. Only when both have stored it does the single thread that owns the balances apply the changes and reply. Requests that arrive meanwhile go into "
    f"the next record. The replica repairs corrupt records and can take over if the first machine is lost. A separate process makes snapshots from finished files. With {THREADS} clients "
    f"paying at once it confirms {RATE} payments a second. Below, the deterministic simulator: the same code with disk, network, clock and clients generated from one seed, and a checker that "
    "compares every reply with an independent model."
)


def draw(theme):
    d = Diagram(1290, 800, theme, ALT)
    d.group(30, 34, 930, 372, "jwallet_engine: one thread owns every balance, so no locks are needed", "app", "python")
    people = d.node(96, 190, None, f"{THREADS} clients", ["one payment", "each"], glyph="Users")
    net = d.node(276, 190, None, "Network threads", ["parse", "requests"], glyph="Layers", size=54)
    d.wire(people.R, net.L, ink="sync")
    d.text(470, 92, "Waiting", 15.5, 600, "ink", "middle")
    for i in range(12):
        x, y = 418 + (i % 3) * 36, 106 + (i // 3) * 36
        d.box(x, y, 30, 30, r=5, fill="sync", rim=None)
        d.icon("CreditCard", x + 6, y + 6, 18, "paper")
    d.wire(net.R, (412, 190), ink="sync")
    log = d.node(660, 130, None, "Write-ahead log", ["one record per", "batch, on disk"], glyph="Receipt", size=60)
    d.wire((528, 130), log.L, ink="data", label="1", at=(576, 130))
    books = d.node(860, 130, None, "Balances", ["changed once", "stored on both"], glyph="Scale", size=60)
    d.wire(log.R, books.L, ink="good", label="4")
    d.wire((860, 228), (860, 330), (96, 330), (96, 290), ink="good", label="5 replies are sent only now", at=(480, 330))
    d.text(48, 374, "While one record is being written, new requests form the next batch. No batching delay.", 15, 400, "soft")

    d.group(984, 34, 276, 372, "Second machine", "watch", glyph="Layers")
    d.node(1122, 130, None, "Log replica", ["byte-for-byte copy,", "on its own disk"], glyph="Receipt", size=60)
    d.wire((648, 90), (648, 64), (1134, 64), (1134, 92), ink="watch", label="2", at=(760, 64))
    d.wire((1110, 96), (1110, 80), (672, 80), (672, 96), ink="good", label="3 acknowledged", at=(880, 80))
    d.text(1010, 284, "A corrupt block on either side", 15, 400, "soft")
    d.text(1010, 304, "is repaired from the other. If", 15, 400, "soft")
    d.text(1010, 324, "the engine's machine is lost,", 15, 400, "soft")
    d.text(1010, 344, "the replica has every record", 15, 400, "soft")

    d.group(30, 430, 1230, 200, "Deterministic simulator: the same code with simulated disk, network and clock. One seed reproduces any failure", "bad", glyph="Activity")
    seed = d.node(110, 516, None, "seed 7", ["always the", "same run"], glyph="Search", size=54)
    troubles = [
        ("Lock", "Power loss", "during a write"),
        ("X", "Disk corruption", "long after the write"),
        ("RefreshCw", "Network faults", "lost, repeated, late, corrupt"),
        ("Clock", "Clock jumps", "minutes, both directions"),
    ]
    for i, (glyph, name, what) in enumerate(troubles):
        x, y = 210 + (i % 2) * 306, 482 + (i // 2) * 66
        d.box(x, y, 292, 54, r=6, fill="panel", rim="bad", width=1.3)
        d.icon(glyph, x + 12, y + 14, 26, "bad")
        d.text(x + 50, y + 23, name, 15.5, 600)
        d.text(x + 50, y + 43, what, 14.5, 400, "soft")
    d.wire(seed.R, (204, 516), ink="bad")
    judge = d.node(900, 516, "python", "Checker", ["independent model"], size=58)
    d.wire((814, 516), judge.L, ink="watch")
    d.text(1000, 496, "Is every reply linearizable?", 15, 400, "soft")
    d.text(1000, 521, "Is every cent accounted for?", 15, 400, "soft")
    d.text(1000, 546, "Did every request get a reply?", 15, 400, "soft")

    d.panel(30, 654, 400, 118, "Shadow mode", ["Follows every CockroachDB commit. About", "once a second, every changed balance is", "compared between the two"], 15.5)
    d.panel(454, 654, 392, 118, "Testing the simulator", ["21 bugs were injected on purpose, such as", "replying before the disk write. It found", "all 21 of them"], 15.5)
    d.panel(868, 654, 392, 118, "Limitations", ["It stops if either machine is lost, until an", "operator acts. It runs beside the ledger,", "and nothing depends on it"], 15.5)
    d.key(("sync", None, "request"), ("data", None, "write to disk"), ("watch", None, "copy to the second machine"), ("good", None, "confirmation"), ("bad", None, "injected faults"))
    return d
