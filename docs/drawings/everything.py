"""Every part on at once, and killed one after another. Figures: docs/scorecard.md, "Everything at once"."""

from tech import Diagram

ALT = (
    "Everything at once, on one Kubernetes machine with 4 processors. While customers paid, every part was killed without warning, one after another every 25 seconds: core, edge_api, Redis, Kafka, "
    "ClickHouse, the schema registry, the data lake and its storage, Flink, Temporal and its database, Vault, the watchers, a proxy, the mesh, KEDA, Argo, the workers and CockroachDB. "
    "In two runs all 7,810 requests each were answered, 97.6 and 96.1 percent of them at the first try, and none of 2,329 confirmed money moves was lost. Afterwards the ledger, the sealed "
    "log, and the data lake agreed. Cells, regions, shadow testing, the ledger engine and the copies setup were not part of it."
)
PARTS = [
    ("ruby", "core"), ("rails", "edge_api"), ("redis", "Redis"), ("kafka", "Kafka"), ("clickhouse", "ClickHouse"), ("apicurio", "Apicurio"), ("spark", "Spark"),
    ("seaweedfs", "SeaweedFS"), ("flink", "Flink"), ("temporal", "Temporal"), ("postgres", "Postgres"), ("vault", "Vault"), ("grafana", "the watchers"), ("istio", "a proxy"),
    ("istio", "the mesh"), ("keda", "KEDA"), ("argo", "Argo"), ("ruby", "the workers"), ("cockroach", "CockroachDB"),
]  # fmt: skip


def draw(theme):
    d = Diagram(1290, 850, theme, ALT)
    people = d.node(90, 250, None, "Customers", ["15 requests", "a second"], glyph="Users")
    d.group(190, 34, 1070, 470, "One Kubernetes machine: every part killed without warning, one after another every 25 seconds", "cluster", "kubernetes")
    d.wire(people.R, (190, 250), ink="sync")
    for i, (logo, name) in enumerate(PARTS):
        row, place = divmod(i, 7)
        x, y = 268 + place * 152, 128 + row * 134
        d.node(x, y, logo, name, size=58, title_size=16)
        d.box(x + 16, y - 42, 26, 26, r=13, fill="bad", rim=None)
        d.icon("X", x + 21, y - 37, 16, "paper")
    d.text(950, 388, "Then core's logins were cut off", 15.5, 400, "soft")
    d.text(950, 410, "and a changefeed cancelled. Each", 15.5, 400, "soft")
    d.text(950, 432, "part came back by itself", 15.5, 400, "soft")

    for x, value, words, ink in (
        (40, "7,810 of 7,810", "requests answered, in each of two runs", "ink"),
        (460, "97.6% and 96.1%", "of them at the first try", "ink"),
        (868, "0 of 2,329", "confirmed money moves lost", "good"),
    ):
        d.text(x, 562, value, 27, 700, ink, tabular=True)
        d.text(x, 588, words, 16, 400, "soft")
    d.panel(
        30,
        622,
        392,
        196,
        "Compared afterwards",
        ["Every journal adds up to zero. Every", "balance is what its lines add up to, and", "every journal is sealed. The data lake is", "the same as the database in all", "260,299 rows"],
        15.5,
    )
    d.panel(
        449,
        622,
        392,
        196,
        "What it costs",
        ["With everything on, this machine serves", "about 20 everyday requests a second. At", "30 it turns pages away, never payments.", "Without the extras it serves 150, in", "another setup"],
        15.5,
    )
    d.panel(
        868,
        622,
        392,
        196,
        "Not part of it",
        ["Cells and regions ran by themselves.", "Shadow testing, the ledger engine and the", "copies setup were never on together with", "the rest. Nothing ran on several machines"],
        15.5,
    )
    return d
