"""The log of everything in the books, and who would notice a change."""

from tech import Diagram

ALT = (
    "The tamper-evident ledger log. Core commits a payment to the ledger; the payment path is unchanged. A changefeed tells a separate process, core-ledger-log, which hashes the journal and "
    "its postings and appends the result as the next leaf of a Merkle tree. Each batch ends in a signed checkpoint: the size and the root hash. The proof that a payment is in the tree is the "
    "list of sibling hashes up to the root: three for eight entries, twenty for a million. Three parties verify the log: the nightly check in Python recomputes every hash from the ledger, a "
    "customer's device stores the last checkpoint and checks that the log is append-only, and a public log can keep a copy."
)


def draw(theme):
    d = Diagram(1290, 670, theme, ALT)
    # The payment, and what follows it
    d.group(30, 34, 400, 386, "Payment path, unchanged", "app", glyph="CreditCard")
    core = d.node(118, 128, "ruby", "core", "commits a payment", size=54)
    db = d.node(330, 128, "cockroach", "ledger", ["journals and", "postings"], size=54)
    d.wire(core.R, db.L, ink="sync", label="COMMIT")
    d.node(118, 312, "ruby", "core-ledger-log", ["separate process,", "holds the signing key"], size=54)
    d.wire(db.B, (330, 302), (149, 302), ink="event", label="changefeed", at=(246, 302))

    # The tree
    d.group(454, 34, 460, 386, "Merkle tree: one leaf per journal", "data", glyph="Layers")
    xs = [492 + i * 55 for i in range(8)]
    rows = {0: xs, 1: [(xs[i] + xs[i + 1]) / 2 for i in range(0, 8, 2)]}
    rows[2] = [(rows[1][0] + rows[1][1]) / 2, (rows[1][2] + rows[1][3]) / 2]
    rows[3] = [sum(rows[2]) / 2]
    ys = {0: 318, 1: 246, 2: 174, 3: 106}
    way, beside = {(0, 5), (1, 2), (2, 1), (3, 0)}, {(0, 4), (1, 3), (2, 0)}
    for level in range(3):
        for i, x in enumerate(rows[level]):
            ink = "good" if (level, i) in way else "edge"
            d.rule(x, ys[level] - 17, rows[level + 1][i // 2], ys[level + 1] + 17, ink=ink, width=3 if ink == "good" else 1.6)
    for level, places in rows.items():
        for i, x in enumerate(places):
            on, by = (level, i) in way, (level, i) in beside
            w = 118 if level == 3 else 44
            d.box(x - w / 2, ys[level] - 17, w, 34, r=5, fill="good" if on else "panel", rim="good" if on or by else "edge", width=2.4 if by else 1.4)
            words = "root" if level == 3 else str(i + 1) if level == 0 else ""
            d.text(x, ys[level] + 5.5, words, 15.5, 600, "paper" if on else "soft", "middle", tabular=True)
    d.text(684, 362, "Entry 6 is proved by the 3 outlined sibling hashes.", 15, 400, "soft", "middle")
    d.text(684, 384, "For a million entries a proof has 20 hashes, about 640 bytes.", 15, 400, "soft", "middle")
    d.wire((149, 326), (440, 326), (440, 106), (620, 106), ink="data", label="signs", at=(546, 106))

    # Who holds us to it
    d.group(938, 34, 322, 386, "Tamper detection", "good", glyph="Eye")
    d.node(988, 118, None, "Customer's device", ["stores the last root, checks", "the log is append-only"], size=50, glyph="Phone", side=True, title_size=16.5, sub_size=14.5)
    d.node(988, 222, "python", "Nightly check", ["separate code, recomputes", "every hash from the ledger"], size=50, side=True, title_size=16.5, sub_size=14.5)
    d.node(988, 326, None, "Public log", ["run by a third party;", "built, off by default"], size=50, glyph="BookOpen", side=True, title_size=16.5, sub_size=14.5)

    d.panel(30, 446, 400, 190, "Leaf contents", [
        "One salted hash for the journal, and one for",
        "each of its postings, hashed together.",
        "A receipt shows the reader's own postings and",
        "only hashes of the others, so the shop never",
        "sees which wallet paid. The salt prevents",
        "guessing the hidden values.",
    ], 15.5)  # fmt: skip
    d.panel(454, 446, 460, 190, "Checkpoint contents", [
        "",
        "",
        "",
        "Signed with ECDSA P-256, verifiable in any browser.",
        "Each checkpoint must extend the previous one.",
    ], 15.5)  # fmt: skip
    for i, (value, words) in enumerate([("jwallet/books/0a1b2c3d", "log name"), ("700", "number of entries"), ("K8xSPTW+t+gRfRlHjV…", "root hash")]):
        d.text(470, 499 + i * 22, value, 15.5, 500, "ink")
        d.text(668, 499 + i * 22, words, 15.5, 400, "soft")
    d.panel(938, 446, 322, 190, "Limitations", [
        "It detects changes, it does not prevent",
        "them, and only for a client that saw an",
        "earlier root. A wrong entry is sealed like",
        "a correct one. Someone with the database",
        "and the signing key could still deceive",
        "clients that never checked before.",
    ], 15.5)  # fmt: skip
    d.key(("sync", None, "commit"), ("event", None, "event"), ("data", None, "signature"))
    return d
