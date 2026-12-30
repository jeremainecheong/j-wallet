"""The log of everything in the books, and who would notice a change."""

from tech import Diagram

ALT = (
    "The sealed log. Core commits a payment to the ledger and is done. The database's changefeed tells a separate process, core-ledger-log, which hashes the "
    "journal and its postings and adds it as the next leaf of a Merkle tree. Each batch ends in a signed checkpoint: the size and the root. A proof that one "
    "payment is in the tree is the hashes beside its way to the root: three for eight entries, twenty for a million. Three readers hold it to that: the "
    "nightly check in Python works every hash out again from the books, a customer's device remembers the last checkpoint and asks for proof that the log "
    "only grew, and a public log can keep a copy."
)


def draw(theme):
    d = Diagram(1290, 670, theme, ALT)
    # The payment, and what follows it
    d.group(30, 34, 400, 386, "Paying knows nothing of it", "app", glyph="CreditCard")
    core = d.node(118, 128, "ruby", "core", "commits a payment", size=54)
    db = d.node(330, 128, "cockroach", "ledger", ["journals and", "postings"], size=54)
    d.wire(core.R, db.L, ink="sync", label="COMMIT")
    log = d.node(118, 312, "ruby", "core-ledger-log", ["a process of its own,", "holds the signing key"], size=54)
    d.wire(db.B, (330, 302), (149, 302), ink="event", label="changefeed", at=(246, 302))

    # The tree
    d.group(454, 34, 460, 386, "Each journal is a leaf, each box above hashes two", "data", glyph="Layers")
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
    d.text(684, 362, "Entry 6 is proved by the 3 outlined hashes beside its way up.", 15, 400, "soft", "middle")
    d.text(684, 384, "Among a million entries it takes 20, about 640 bytes.", 15, 400, "soft", "middle")
    d.wire((149, 326), (440, 326), (440, 106), (620, 106), ink="data", label="signs", at=(546, 106))

    # Who holds us to it
    d.group(938, 34, 322, 386, "Who would notice", "good", glyph="Eye")
    d.node(988, 118, None, "A customer's device", ["remembers the last root,", "asks for proof it only grew"], size=50, glyph="Phone", side=True, title_size=16.5, sub_size=14.5)
    d.node(988, 222, "python", "The nightly check", ["other code, works out every", "hash again from the books"], size=50, side=True, title_size=16.5, sub_size=14.5)
    d.node(988, 326, None, "A public log", ["run by somebody else;", "built, and off until wanted"], size=50, glyph="BookOpen", side=True, title_size=16.5, sub_size=14.5)

    d.panel(30, 446, 400, 190, "What is in a leaf", [
        "One salted hash for the journal, and one for",
        "each of its postings, hashed together.",
        "So a receipt can show the reader's own lines",
        "and give the others as hashes: the shop never",
        "sees which wallet paid, and a guess cannot be",
        "tried out without the salt.",
    ], 15.5)  # fmt: skip
    d.panel(454, 446, 460, 190, "What a checkpoint says", [
        "",
        "",
        "",
        "Signed with ECDSA P-256, which every browser can",
        "check. The next one must begin with this one.",
    ], 15.5)  # fmt: skip
    for i, (value, words) in enumerate([("jwallet/books/0a1b2c3d", "whose log"), ("700", "how many entries"), ("K8xSPTW+t+gRfRlHjV…", "the root over all of them")]):
        d.text(470, 499 + i * 22, value, 15.5, 500, "ink")
        d.text(668, 499 + i * 22, words, 15.5, 400, "soft")
    d.panel(938, 446, 322, 190, "What it cannot do", [
        "It stops nobody. It makes a change",
        "show, to anyone who looked before.",
        "A wrong entry is sealed as",
        "faithfully as a right one.",
        "Whoever has the database and the",
        "key fools only those who never looked.",
    ], 15.5)  # fmt: skip
    return d
