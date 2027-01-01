"""A release nobody notices, and the way back."""

from tech import Diagram

ALT = (
    "A release. Migrations are checked first: they must be compatible with the running version and safe to run again. A backup is taken, the new tables and columns are added, then services "
    "are updated one at a time: the new replica must be ready before the old one drains its requests and stops. If a service does not become ready, the previous release is restored "
    "automatically. With one service at a time 1 of 13,931 requests failed on the first try, against 69 of 12,525 with all at once."
)


def draw(theme):
    d = Diagram(1290, 600, theme, ALT)
    y = 110
    steps = [
        ("github", None, "Check", ["migrations compatible", "with the live version"]),
        ("docker", None, "Images", ["one tag for", "every service"]),
        ("aws-s3", None, "Backup", ["only when there are", "migrations to run"]),
        ("cockroach", None, "Migrate", ["additive only;", "idempotent"]),
    ]
    before = None
    for i, (logo, glyph, name, rows) in enumerate(steps):
        logo, glyph = (None, "ShieldCheck") if logo == "github" else (logo, glyph)
        node = d.node(98 + i * 184, y, logo, name, rows, glyph=glyph)
        if before:
            d.wire(before.R, node.L, ink="sync")
        before = node
    d.group(768, 34, 492, 190, "Rolling update, one service at a time", "cluster", "kubernetes")
    d.wire(before.R, (762, y), ink="sync")
    old = d.node(826, 124, "ruby", "old replica", size=52, title_size=16)
    new = d.node(1010, 124, "ruby", "new replica", size=52, title_size=16, rim="good")
    d.wire(old.R, new.L, ink="good", label="ready?")
    d.text(1060, 108, "The old replica stops only", 15, 400, "soft")
    d.text(1060, 129, "after the new one is ready,", 15, 400, "soft")
    d.text(1060, 150, "and drains its requests", 15, 400, "soft")

    d.wire((1014, 224), (1014, 262), (98, 262), (98, 290), ink="bad", dash="6 4", label="not ready in 5 minutes: automatic rollback to the previous release", at=(560, 262))
    d.node(98, 334, None, "Roll back", ["the last 3", "releases are kept"], glyph="RefreshCw", size=56)

    # What may change together
    d.group(230, 300, 1030, 128, "Why rollback is always safe: breaking schema changes are split over several releases", "app", glyph="Repeat", dash="7 5")
    for i, (n_, a, b) in enumerate(
        (
            ("Release 1", "add the new column, write to both,", "read either"),
            ("Release 2", "read the new column, stop", "writing the old one"),
            ("Release 3", "drop the old column: no running", "version uses it"),
        )
    ):
        x = 252 + i * 338
        d.box(x, 338, 316, 74, r=6, fill="panel", rim="edge", width=1.2)
        d.text(x + 14, 361, n_, 15.5, 600)
        d.text(x + 14, 382, a, 14.5, 400, "soft")
        d.text(x + 14, 401, b, 14.5, 400, "soft")

    d.text(40, 474, "Requests that failed on the first try during a release and rollback, at 30 requests a second", 17, 600)
    for yy, name, value, ink, words in (
        (500, "All services at once", 69 / 12525, "bar", "69 of 12,525; 99th percentile 4.3 s"),
        (542, "One at a time, now", 1 / 13931, "good", "1 of 13,931; 99th percentile under a second. No payment lost in either case"),
    ):
        d.text(218, yy + 19, name, 16, 500, "ink", "end")
        w = max(value / (69 / 12525) * 380, 5)
        d.box(236, yy, w, 26, r=4, fill=ink, rim=None)
        d.text(236 + w + 12, yy + 19, words, 15.5, 400, "soft")
    d.key(("sync", None, "next step"), ("good", None, "health check"), ("bad", "6 4", "automatic rollback"))
    return d
