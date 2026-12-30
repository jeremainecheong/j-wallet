"""A release nobody notices, and the way back."""

from tech import Diagram

ALT = (
    "A release. Migrations are checked first: they may not break the version that is running, and can be run again. A backup is taken, the new tables and columns are added, "
    "then one service at a time is replaced: the new copy has to be ready before the old one stops, and the old one finishes what it is doing. If a service does "
    "not come up, the release before is put back by itself. With one service at a time 1 of 13,931 first tries failed, against 69 of 12,525 all at once."
)


def draw(theme):
    d = Diagram(1290, 600, theme, ALT)
    y = 110
    steps = [
        ("github", None, "Check", ["migrations are safe", "for the live version"]),
        ("docker", None, "Images", ["one tag for", "every service"]),
        ("aws-s3", None, "Backup", ["only when there are", "migrations to run"]),
        ("cockroach", None, "Migrate", ["add, never take away;", "safe to run again"]),
    ]
    before = None
    for i, (logo, glyph, name, rows) in enumerate(steps):
        logo, glyph = (None, "ShieldCheck") if logo == "github" else (logo, glyph)
        node = d.node(98 + i * 184, y, logo, name, rows, glyph=glyph)
        if before:
            d.wire(before.R, node.L, ink="sync")
        before = node
    d.group(768, 34, 492, 190, "Then one service at a time", "cluster", "kubernetes")
    d.wire(before.R, (762, y), ink="sync")
    old = d.node(826, 124, "ruby", "old copy", size=52, title_size=16)
    new = d.node(1010, 124, "ruby", "new copy", size=52, title_size=16, rim="good")
    d.wire(old.R, new.L, ink="good", label="ready?")
    d.text(1060, 108, "The old one stops only", 15, 400, "soft")
    d.text(1060, 129, "after the new one answers,", 15, 400, "soft")
    d.text(1060, 150, "and finishes its requests", 15, 400, "soft")

    d.wire((1014, 224), (1014, 262), (98, 262), (98, 290), ink="bad", dash="6 4", label="not up in 5 minutes: the release before goes back by itself", at=(560, 262))
    d.node(98, 334, None, "Roll back", ["the last 3", "releases are kept"], glyph="RefreshCw", size=56)

    # What may change together
    d.group(230, 300, 1030, 128, "Why going back always works: a change that would break the old version is split over several", "app", glyph="Repeat", dash="7 5")
    for i, (n_, a, b) in enumerate(
        (
            ("Release 1", "add the new column, write to both,", "read whichever is there"),
            ("Release 2", "read the new one, stop writing", "the old one"),
            ("Release 3", "drop the old column: nobody", "running still names it"),
        )
    ):
        x = 252 + i * 338
        d.box(x, 338, 316, 74, r=6, fill="panel", rim="edge", width=1.2)
        d.text(x + 14, 361, n_, 15.5, 600)
        d.text(x + 14, 382, a, 14.5, 400, "soft")
        d.text(x + 14, 401, b, 14.5, 400, "soft")

    d.text(40, 474, "First tries that failed during a release and the way back, at 30 requests a second", 17, 600)
    for yy, name, value, ink, words in (
        (500, "All services at once", 69 / 12525, "bar", "69 of 12,525, and the slowest 1% took 4.3 s"),
        (542, "One at a time, now", 1 / 13931, "good", "1 of 13,931, and the slowest 1% took under a second. No payment was lost either way"),
    ):
        d.text(218, yy + 19, name, 16, 500, "ink", "end")
        w = max(value / (69 / 12525) * 380, 5)
        d.box(236, yy, w, 26, r=4, fill=ink, rim=None)
        d.text(236 + w + 12, yy + 19, words, 15.5, 400, "soft")
    return d
